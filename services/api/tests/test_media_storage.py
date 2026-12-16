"""Acceptance contract for the private S3-compatible Django storage adapter."""

from __future__ import annotations

import threading
from hashlib import sha256
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from io import BytesIO
from typing import Protocol, cast

import pytest
import sentry_sdk
from botocore.exceptions import ClientError, EndpointConnectionError
from django.core.files import File
from django.core.files.base import ContentFile

from media.keys import create_image_key
from media.storage import S3MediaStorage
from tests.observability_test_support import (
    capture_json_stdout,
    identity,
    sentry_capturing,
)


class FakeS3Client:
    """Record S3 calls without a network client or credential-bearing output."""

    def __init__(self) -> None:
        self.calls: list[tuple[str, dict[str, object]]] = []
        self.head_error: BaseException | None = None
        # Raised by every network operation, for provider-failure contracts.
        self.error: BaseException | None = None

    def put_object(self, **kwargs: object) -> object:
        self.calls.append(("put_object", kwargs))
        if self.error is not None:
            raise self.error
        return {}

    def get_object(self, **kwargs: object) -> dict[str, object]:
        self.calls.append(("get_object", kwargs))
        if self.error is not None:
            raise self.error
        return {"Body": BytesIO(b"stored-content")}

    def head_object(self, **kwargs: object) -> dict[str, object]:
        self.calls.append(("head_object", kwargs))
        if self.error is not None:
            raise self.error
        if self.head_error is not None:
            raise self.head_error
        return {"ContentLength": 14}

    def delete_object(self, **kwargs: object) -> object:
        self.calls.append(("delete_object", kwargs))
        if self.error is not None:
            raise self.error
        return {}

    def generate_presigned_url(self, operation: str, **kwargs: object) -> str:
        self.calls.append(
            ("generate_presigned_url", {"operation": operation, **kwargs})
        )
        return "https://read.example.test/private-object"


class RecordingClientFactory:
    """Observe boto3 client construction without exposing credential reprs."""

    def __init__(self, client: FakeS3Client) -> None:
        self.client = client
        self.calls: list[tuple[str, dict[str, object]]] = []

    def __call__(self, service_name: str, **kwargs: object) -> FakeS3Client:
        self.calls.append((service_name, kwargs))
        return self.client


class StaticClientFactory:
    """Provide the fake through S3MediaStorage's structural client protocol."""

    def __init__(self, client: FakeS3Client) -> None:
        self.client = client

    def __call__(self, *_args: object, **_kwargs: object) -> FakeS3Client:
        return self.client


class SignatureV4Config(Protocol):
    """The public botocore configuration field asserted by this contract."""

    signature_version: str
    connect_timeout: float
    read_timeout: float
    retries: dict[str, object]


@pytest.fixture
def client() -> FakeS3Client:
    return FakeS3Client()


@pytest.fixture
def storage(client: FakeS3Client) -> S3MediaStorage:
    return S3MediaStorage(
        endpoint_url="https://r2.example.test",
        bucket_name="development-media",
        region_name="auto",
        access_key_id="test-access-key",
        secret_access_key="test-" + "secret-" + "value",
        client_factory=StaticClientFactory(client),
    )


def assert_bucket_and_key(call: tuple[str, dict[str, object]], key: str) -> None:
    """Every object operation stays in the configured bucket and validated namespace."""
    _, arguments = call
    assert arguments["Bucket"] == "development-media"
    assert arguments["Key"] == key


def client_error(code: str) -> ClientError:
    """Create the locked botocore error type returned by S3-compatible APIs."""
    return ClientError({"Error": {"Code": code, "Message": "test error"}}, "HeadObject")


def test_s3_storage_uses_configured_bucket_and_key_for_all_object_operations(
    storage: S3MediaStorage, client: FakeS3Client
) -> None:
    key = "images/0123456789abcdef0123456789abcdef.jpg"

    assert storage.save(key, ContentFile(b"canonical-content")) == key
    opened: File[bytes] = cast(
        "File[bytes]",
        storage.open(key),  # pyright: ignore[reportUnknownMemberType] - Django Storage.open omits its concrete File generic.
    )
    assert opened.read() == b"stored-content"
    assert storage.exists(key) is True
    storage.delete(key)

    operation_names = [operation for operation, _ in client.calls]
    assert operation_names == [
        "put_object",
        "get_object",
        "head_object",
        "delete_object",
    ]
    for call in client.calls:
        assert_bucket_and_key(call, key)
    assert client.calls[0][1]["Body"] == b"canonical-content"


def test_s3_storage_configures_a_signature_v4_client_with_only_its_supplied_s3_values() -> (
    None
):
    client = FakeS3Client()
    factory = RecordingClientFactory(client)
    secret = "test-" + "secret-" + "value"
    storage = S3MediaStorage(
        endpoint_url="https://r2.example.test",
        bucket_name="development-media",
        region_name="auto",
        access_key_id="test-access-key",
        secret_access_key=secret,
        client_factory=factory,
    )

    assert storage.exists("images/0123456789abcdef0123456789abcdef.jpg") is True

    assert len(factory.calls) == 1
    service_name, arguments = factory.calls[0]
    assert service_name == "s3"
    assert arguments["endpoint_url"] == "https://r2.example.test"
    assert arguments["region_name"] == "auto"
    assert arguments["aws_access_key_id"] == "test-access-key"
    assert (
        sha256(str(arguments["aws_secret_access_key"]).encode()).digest()
        == sha256(secret.encode()).digest()
    )
    config = cast(SignatureV4Config, arguments["config"])
    assert config.signature_version == "s3v4"
    assert 0 < config.connect_timeout < 30
    assert 0 < config.read_timeout < 30
    retry_configuration = config.retries
    assert retry_configuration.get("mode") == "standard"
    total_attempts = retry_configuration.get("total_max_attempts")
    assert isinstance(total_attempts, int)
    assert 1 <= total_attempts <= 3
    assert total_attempts * (config.connect_timeout + config.read_timeout) <= 30


@pytest.mark.parametrize(
    "unsafe_key",
    (
        "images/0123456789abcdef0123456789abcdef.gif",
        "../../development-media/private.jpg",
        "images/not-a-key.jpg",
    ),
)
def test_s3_storage_rejects_unvalidated_keys_before_client_access(
    storage: S3MediaStorage, client: FakeS3Client, unsafe_key: str
) -> None:
    def open_unsafe_key() -> None:
        storage.open(unsafe_key)  # pyright: ignore[reportUnknownMemberType] - return type is irrelevant to this rejection-only assertion.

    for operation in (
        lambda: storage.save(unsafe_key, ContentFile(b"content")),
        open_unsafe_key,
        lambda: storage.exists(unsafe_key),
        lambda: storage.delete(unsafe_key),
        lambda: storage.url(unsafe_key),
    ):
        with pytest.raises(ValueError):
            operation()

    assert client.calls == []


def test_s3_storage_generates_only_a_ten_minute_get_read_url(
    storage: S3MediaStorage, client: FakeS3Client
) -> None:
    key = "images/0123456789abcdef0123456789abcdef.webp"

    url = storage.url(key)

    assert url == "https://read.example.test/private-object"
    assert client.calls == [
        (
            "generate_presigned_url",
            {
                "operation": "get_object",
                "Params": {"Bucket": "development-media", "Key": key},
                "ExpiresIn": 600,
            },
        )
    ]


@pytest.mark.parametrize("requested_expiry", (1, 599, 601, 3_600))
def test_s3_storage_cannot_override_the_fixed_presigned_read_expiry(
    client: FakeS3Client, requested_expiry: int
) -> None:
    """Non-600 input must fail closed or still generate the fixed 600-second URL."""
    try:
        configured_storage = S3MediaStorage(
            endpoint_url="https://r2.example.test",
            bucket_name="development-media",
            region_name="auto",
            access_key_id="test-access-key",
            secret_access_key="test-" + "secret-" + "value",
            url_expiry_seconds=requested_expiry,
            client_factory=StaticClientFactory(client),
        )
    except ValueError:
        return

    configured_storage.url("images/0123456789abcdef0123456789abcdef.jpg")

    assert client.calls[-1] == (
        "generate_presigned_url",
        {
            "operation": "get_object",
            "Params": {
                "Bucket": "development-media",
                "Key": "images/0123456789abcdef0123456789abcdef.jpg",
            },
            "ExpiresIn": 600,
        },
    )


@pytest.mark.parametrize("not_found_code", ("404", "NoSuchKey", "NotFound"))
def test_s3_storage_exists_returns_false_only_for_s3_not_found_errors(
    storage: S3MediaStorage, client: FakeS3Client, not_found_code: str
) -> None:
    client.head_error = client_error(not_found_code)

    assert storage.exists("images/0123456789abcdef0123456789abcdef.jpg") is False


@pytest.mark.parametrize("error_code", ("AccessDenied", "InternalError", "SlowDown"))
def test_s3_storage_exists_reraises_non_not_found_s3_errors(
    storage: S3MediaStorage, client: FakeS3Client, error_code: str
) -> None:
    raised = client_error(error_code)
    client.head_error = raised

    with pytest.raises(ClientError) as captured:
        storage.exists("images/0123456789abcdef0123456789abcdef.jpg")

    assert captured.value is raised


def test_s3_storage_exists_reraises_connectivity_errors(
    storage: S3MediaStorage, client: FakeS3Client
) -> None:
    raised = EndpointConnectionError(endpoint_url="https://r2.example.test")
    client.head_error = raised

    with pytest.raises(EndpointConnectionError) as captured:
        storage.exists("images/0123456789abcdef0123456789abcdef.jpg")

    assert captured.value is raised


class _DeleteAccepted(BaseHTTPRequestHandler):
    def do_DELETE(self) -> None:
        self.send_response(204)
        self.end_headers()

    def log_message(self, format: str, *args: object) -> None:
        del format, args


def test_the_image_key_in_the_url_reaches_neither_stdout_nor_sentry() -> None:
    """The key is in the request path, which the SDK puts in spans and breadcrumbs.

    A real boto3 client and a local server, so every SDK integration runs.
    """
    keys = [create_image_key(extension) for extension in ("jpg", "png", "webp")]
    server = ThreadingHTTPServer(("127.0.0.1", 0), _DeleteAccepted)
    thread = threading.Thread(target=server.serve_forever)
    thread.start()
    try:
        with (
            sentry_capturing(identity(), traces_sample_rate=1.0) as transport,
            capture_json_stdout() as stdout,
        ):
            storage = S3MediaStorage(
                endpoint_url=f"http://127.0.0.1:{server.server_port}",
                bucket_name="synthetic-bucket",
                access_key_id="synthetic-access-key",
                secret_access_key="synthetic-secret-key",
                region_name="auto",
            )
            with sentry_sdk.start_transaction(name="synthetic-deletion"):
                for key in keys:
                    storage.delete(key)
            sentry_sdk.capture_message("synthetic-event-after-the-call")
            sentry_sdk.flush()
    finally:
        server.shutdown()
        thread.join()
        server.server_close()

    [transaction] = transport.transactions()
    [event] = transport.events()
    # Sentry still records each call, so these checks see the URLs it was given.
    assert "synthetic-bucket" in str(transaction["spans"])
    assert "synthetic-bucket" in str(event["breadcrumbs"])
    for key in keys:
        assert key not in transport.serialized()
        assert key not in stdout.text
