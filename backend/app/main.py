import asyncio
import logging
import secrets
import time
import uuid
from collections import defaultdict, deque
from contextlib import asynccontextmanager

import httpx
from fastapi import Depends, FastAPI, HTTPException, Request
from fastapi.responses import JSONResponse
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer

from .config import Settings
from .writing import MimoClient, UpstreamFailure, WritingRequest, WritingResponse


logger = logging.getLogger("teleprompter")
logger.setLevel(logging.INFO)
if not logger.handlers:
    handler = logging.StreamHandler()
    handler.setFormatter(logging.Formatter("%(asctime)s %(levelname)s %(message)s"))
    logger.addHandler(handler)
bearer = HTTPBearer(auto_error=False)


class Admission:
    """Single-event-loop admission; deliberately used with one Uvicorn worker."""

    def __init__(self):
        self.history: dict[str, deque[float]] = defaultdict(deque)
        self.active = 0

    def acquire(self, member: str):
        now = time.monotonic()
        history = self.history[member]
        while history and history[0] <= now - 60:
            history.popleft()
        if self.active >= 2 or len(history) >= 10:
            raise HTTPException(429, "请求过于频繁，请稍后重试", headers={"Retry-After": "60"})
        history.append(now)
        self.active += 1

    def release(self):
        self.active -= 1


def create_app(settings: Settings | None = None, transport: httpx.AsyncBaseTransport | None = None) -> FastAPI:
    @asynccontextmanager
    async def lifespan(app: FastAPI):
        app.state.settings = settings or Settings.from_env()
        app.state.admission = Admission()
        async with httpx.AsyncClient(
            transport=transport, timeout=httpx.Timeout(120, connect=10),
            follow_redirects=False,
        ) as client:
            app.state.writer = MimoClient(app.state.settings, client)
            yield

    app = FastAPI(title="提词器 AI 服务", lifespan=lifespan, docs_url=None, redoc_url=None, openapi_url=None)

    @app.middleware("http")
    async def metadata(request: Request, call_next):
        request_id = str(uuid.uuid4())
        start = time.monotonic()
        response = await call_next(request)
        response.headers["X-Request-ID"] = request_id
        response.headers["Cache-Control"] = "no-store"
        logger.info("request_id=%s status=%s elapsed_ms=%d", request_id, response.status_code, (time.monotonic() - start) * 1000)
        return response

    async def authenticate(request: Request, credential: HTTPAuthorizationCredentials | None = Depends(bearer)) -> str:
        if credential and credential.scheme.lower() == "bearer":
            for name, token in request.app.state.settings.access_tokens.items():
                if secrets.compare_digest(credential.credentials.encode(), token.encode()):
                    return name
        raise HTTPException(401, "内部访问码无效", headers={"WWW-Authenticate": "Bearer"})

    @app.exception_handler(UpstreamFailure)
    async def upstream_error(_: Request, error: UpstreamFailure):
        messages = {429: "请求过于频繁，请稍后重试", 502: "AI 服务暂时不可用", 504: "生成超时，请手动重试"}
        return JSONResponse(status_code=error.status, content={"detail": messages[error.status]})

    @app.get("/healthz")
    async def health():
        return {"status": "ok"}

    @app.get("/api/v1/status")
    async def status(_: str = Depends(authenticate)):
        return {"status": "ok"}

    @app.post("/api/v1/writing", response_model=WritingResponse)
    async def writing(body: WritingRequest, request: Request, member: str = Depends(authenticate)):
        gate = request.app.state.admission
        gate.acquire(member)
        generation = asyncio.create_task(request.app.state.writer.generate(body))

        async def watch_disconnect():
            while True:
                await asyncio.sleep(0.2)
                if await request.is_disconnected():
                    return

        disconnected = asyncio.create_task(watch_disconnect())
        try:
            done, _ = await asyncio.wait((generation, disconnected), return_when=asyncio.FIRST_COMPLETED)
            if generation in done:
                return WritingResponse(text=await generation)
            generation.cancel()
            raise HTTPException(499, "请求已取消")
        finally:
            for task in (generation, disconnected):
                if not task.done():
                    task.cancel()
            await asyncio.gather(generation, disconnected, return_exceptions=True)
            gate.release()

    return app


app = create_app()
