import asyncio
import json

import httpx
import pytest
from fastapi.testclient import TestClient

from app.config import Settings
from app.main import create_app


TOKEN = "test-internal-access-code-00000001"
AUTH = {"Authorization": f"Bearer {TOKEN}"}
VALID = {"operation": "generate", "input": "咖啡机", "duration_seconds": 60, "tone": "natural"}


def settings(**overrides):
    return Settings(**{
        "ai_base_url": "https://provider.example/v1",
        "ai_model": "test-model", "ai_api_key": "upstream-test-secret",
        "access_tokens": {"rudi": TOKEN}, **overrides,
    })


def completed(text="这是一段测试口播文案。"):
    return {"choices": [{"finish_reason": "stop", "message": {
        "role": "assistant", "content": text, "reasoning_content": "private reasoning"
    }}]}


def client_for(handler, **overrides):
    return TestClient(create_app(settings(**overrides), httpx.MockTransport(handler)))


def test_auth_and_health_do_not_call_provider():
    def unexpected(_):
        pytest.fail("health/auth must not call the AI provider")
    with client_for(unexpected) as client:
        assert client.get("/healthz").json() == {"status": "ok"}
        assert client.get("/api/v1/status").status_code == 401
        assert client.get("/api/v1/status", headers={"Authorization": "Bearer wrong"}).status_code == 401
        assert client.get("/api/v1/status", headers=AUTH).json() == {"status": "ok"}


@pytest.mark.parametrize("patch", [
    {"input": " \n "}, {"input": "字" * 10001}, {"duration_seconds": 40},
    {"operation": "delete"}, {"tone": "unknown"}, {"input": 12},
])
def test_invalid_request_never_reaches_provider(patch):
    with client_for(lambda _: pytest.fail("invalid input reached provider")) as client:
        assert client.post("/api/v1/writing", json=VALID | patch, headers=AUTH).status_code == 422


def test_success_and_upstream_contract():
    def handler(request):
        assert str(request.url) == "https://provider.example/v1/chat/completions"
        assert request.headers["api-key"] == "upstream-test-secret"
        assert "authorization" not in request.headers
        assert "x-openai-actor-authorization" not in request.headers
        data = json.loads(request.content)
        assert data["messages"][1] == {"role": "user", "content": "咖啡机"}
        assert data["stream"] is False
        assert data["thinking"] == {"type": "disabled"}
        assert data["max_tokens"] == 2400
        assert data["messages"][0]["role"] == "system"
        assert data["model"] == "test-model"
        assert "60" in data["messages"][0]["content"]
        return httpx.Response(200, json=completed())
    with client_for(handler) as client:
        response = client.post("/api/v1/writing", json=VALID | {"input": " 咖啡机 "}, headers=AUTH)
        assert response.status_code == 200
        assert response.json() == {"text": "这是一段测试口播文案。"}
        assert response.headers["X-Request-ID"]


def test_rewrite_preserves_source_and_requests_no_invented_facts():
    def handler(request):
        data = json.loads(request.content)
        assert data["messages"][1]["content"] == "原稿包含产品信息"
        assert "保留" in data["messages"][0]["content"] and "不要编造" in data["messages"][0]["content"]
        return httpx.Response(200, json=completed())
    with client_for(handler) as client:
        assert client.post("/api/v1/writing", json=VALID | {
            "operation": "rewrite", "input": "原稿包含产品信息"
        }, headers=AUTH).status_code == 200


@pytest.mark.parametrize("upstream,expected", [(401, 502), (429, 429), (500, 502), (502, 502)])
def test_upstream_http_errors_are_sanitized(upstream, expected):
    with client_for(lambda _: httpx.Response(upstream, text="secret upstream body")) as client:
        response = client.post("/api/v1/writing", json=VALID, headers=AUTH)
        assert response.status_code == expected
        assert "secret" not in response.text


@pytest.mark.parametrize("body", [
    completed("  "), completed(None), completed(12), completed([{"text": "invalid shape"}]),
    {}, {"choices": []}, {"choices": "bad"}, {"choices": [None]},
    {"choices": [{"finish_reason": "length", "message": {"role": "assistant", "content": "截断正文"}}]},
    {"choices": [{"finish_reason": "content_filter", "message": {"role": "assistant", "content": "拒绝"}}]},
    {"choices": [{"message": {"role": "assistant", "content": "缺少结束标志"}}]},
    {"choices": [{"finish_reason": "stop", "message": {"role": "assistant", "reasoning_content": "只有思考"}}]},
    {"choices": [{"finish_reason": "stop", "message": {"role": "user", "content": "错误角色"}}]},
    {"choices": [{"finish_reason": "stop", "message": None}]},
])
def test_invalid_or_incomplete_response_is_not_success(body):
    with client_for(lambda _: httpx.Response(200, json=body)) as client:
        assert client.post("/api/v1/writing", json=VALID, headers=AUTH).status_code == 502


def test_bad_json_and_network_errors():
    def timeout(_):
        raise httpx.ReadTimeout("secret timeout detail")
    def disconnected(_):
        raise httpx.ConnectError("secret connection detail")
    for handler, status in [(lambda _: httpx.Response(200, text="not json"), 502), (timeout, 504), (disconnected, 502)]:
        with client_for(handler) as client:
            response = client.post("/api/v1/writing", json=VALID, headers=AUTH)
            assert response.status_code == status
            assert "secret" not in response.text


def test_rate_limit_and_no_automatic_retry():
    calls = []
    def handler(request):
        calls.append(request)
        return httpx.Response(502)
    with client_for(handler) as client:
        for _ in range(10):
            assert client.post("/api/v1/writing", json=VALID, headers=AUTH).status_code == 502
        assert client.post("/api/v1/writing", json=VALID, headers=AUTH).status_code == 429
        assert len(calls) == 10


@pytest.mark.asyncio
async def test_global_concurrency_and_cancellation_release_capacity():
    started = asyncio.Event()
    release = asyncio.Event()
    calls = 0
    async def handler(_):
        nonlocal calls
        calls += 1
        if calls == 2:
            started.set()
        await release.wait()
        return httpx.Response(200, json=completed())
    app = create_app(settings(), httpx.MockTransport(handler))
    async with app.router.lifespan_context(app):
        async with httpx.AsyncClient(transport=httpx.ASGITransport(app), base_url="http://test") as client:
            tasks = [asyncio.create_task(client.post("/api/v1/writing", json=VALID, headers=AUTH)) for _ in range(2)]
            await asyncio.wait_for(started.wait(), 2)
            assert (await client.post("/api/v1/writing", json=VALID, headers=AUTH)).status_code == 429
            tasks[0].cancel()
            with pytest.raises(asyncio.CancelledError):
                await tasks[0]
            release.set()
            assert (await tasks[1]).status_code == 200
            assert (await client.post("/api/v1/writing", json=VALID, headers=AUTH)).status_code == 200


@pytest.mark.asyncio
async def test_total_deadline():
    async def handler(_):
        await asyncio.sleep(1)
        return httpx.Response(200, json=completed())
    app = create_app(settings(generation_timeout=0.02), httpx.MockTransport(handler))
    async with app.router.lifespan_context(app):
        async with httpx.AsyncClient(transport=httpx.ASGITransport(app), base_url="http://test") as client:
            assert (await client.post("/api/v1/writing", json=VALID, headers=AUTH)).status_code == 504


def test_logs_omit_input_and_credentials(caplog):
    with client_for(lambda _: httpx.Response(200, json=completed())) as client:
        with caplog.at_level("INFO", logger="teleprompter"):
            client.post("/api/v1/writing", json=VALID | {"input": "private-script-123"}, headers=AUTH)
    assert "status=200" in caplog.text
    assert "private-script-123" not in caplog.text
    assert TOKEN not in caplog.text
    assert "upstream-test-secret" not in caplog.text
