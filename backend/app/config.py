import json
import os
from dataclasses import dataclass
from urllib.parse import urlsplit


@dataclass(frozen=True)
class Settings:
    ai_base_url: str
    ai_model: str
    ai_api_key: str
    access_tokens: dict[str, str]
    generation_timeout: float = 120

    def __post_init__(self):
        url = urlsplit(self.ai_base_url)
        if url.scheme != "https" or not url.hostname or url.username or url.password or url.query or url.fragment:
            raise ValueError("AI_BASE_URL must be an HTTPS base URL without credentials or query")
        if not self.ai_api_key.strip() or not self.ai_model.strip():
            raise ValueError("AI_API_KEY and AI_MODEL are required")
        if not self.access_tokens or any(
            not isinstance(name, str) or not name.strip() or
            not isinstance(token, str) or len(token) < 24 or token.strip() != token
            for name, token in self.access_tokens.items()
        ):
            raise ValueError("APP_ACCESS_TOKENS must map names to access codes of at least 24 characters")
        if len(set(self.access_tokens.values())) != len(self.access_tokens):
            raise ValueError("Every member must have a distinct access code")

    @classmethod
    def from_env(cls):
        try:
            tokens = json.loads(os.environ.get("APP_ACCESS_TOKENS", "{}"))
        except json.JSONDecodeError:
            raise ValueError("APP_ACCESS_TOKENS must be a JSON object") from None
        if not isinstance(tokens, dict):
            raise ValueError("APP_ACCESS_TOKENS must be a JSON object")
        return cls(
            ai_base_url=os.environ.get("AI_BASE_URL", "https://token-plan-cn.xiaomimimo.com/v1").rstrip("/"),
            ai_model=os.environ.get("AI_MODEL", "mimo-v2.6-flash"),
            ai_api_key=os.environ.get("AI_API_KEY", ""),
            access_tokens=tokens,
        )
