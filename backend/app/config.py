"""Configuration settings for BYTEX Core Server."""

from pathlib import Path
from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    app_name: str = "BYTEX CyberDeck X Core Server"
    app_version: str = "3.0.0"
    api_prefix: str = "/api/v1"
    database_url: str = f"sqlite:///{(Path(__file__).resolve().parent.parent / 'bytex_cyberdeck.db').as_posix()}"
    jwt_secret: str = "bytex-cyberdeck-x-local-dev-jwt-key-change-in-prod"
    jwt_algorithm: str = "HS256"
    access_token_expire_minutes: int = 30
    refresh_token_expire_days: int = 7
    owner_email: str = "owner@bytex.local"
    owner_password: str = "BytexOwner#2026!"
    owner_mfa_secret: str = "JBSWY3DPEHPK3PXP"
    ollama_base_url: str = "http://127.0.0.1:11434"

    model_config = SettingsConfigDict(env_prefix="BYTEX_", env_file=".env", extra="ignore")


settings = Settings()
