from types import SimpleNamespace

from etl import store as S


def test_rpc_void_body_is_success(monkeypatch):
    st = S.Store.__new__(S.Store)
    monkeypatch.setattr(st, "_call", lambda *a, **k: SimpleNamespace(content=b"", json=lambda: (_ for _ in ()).throw(ValueError("empty"))), raising=False)
    assert st.rpc("request_students_rebuild") is None


def test_rpc_json_body(monkeypatch):
    st = S.Store.__new__(S.Store)
    monkeypatch.setattr(st, "_call", lambda *a, **k: SimpleNamespace(content=b'{"a":1}', json=lambda: {"a": 1}), raising=False)
    assert st.rpc("x") == {"a": 1}
