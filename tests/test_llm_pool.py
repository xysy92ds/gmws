"""LLM 多密钥池（LLMPool）与 make_llm_from_env 装配逻辑。"""
import os
import unittest

from gmws_agent.llm import LLMPool, LLMError, OpenAICompatLLM, make_llm_from_env


class FakeFactory:
    """可控的 LLM 工厂：按 key 预置行为。"""

    def __init__(self, behaviors: dict[str, object]) -> None:
        self.behaviors = behaviors  # api_key -> dict 响应 或 Exception
        self.calls: list[str] = []

    def __call__(self, **kw):
        key = kw["api_key"]
        self.calls.append(key)
        b = self.behaviors.get(key, {})

        class _L:
            def chat(self, messages, tools=None, temperature=0.2):
                if isinstance(b, Exception):
                    raise b
                if callable(b):
                    return b(messages)
                return b  # dict 响应原样返回

        return _L()


class TestLLMPool(unittest.TestCase):
    def test_single_entry_passthrough(self):
        f = FakeFactory({"k1": {"role": "assistant", "content": "hi"}})
        pool = LLMPool([{"base_url": "u", "api_key": "k1", "model": "m"}], factory=f)
        self.assertEqual(pool.chat([{"role": "user", "content": "x"}])["content"], "hi")

    def test_failover_on_401(self):
        f = FakeFactory({
            "k1": LLMError("LLM HTTP 401: invalid key"),
            "k2": {"role": "assistant", "content": "rescued"},
        })
        pool = LLMPool([
            {"base_url": "u", "api_key": "k1", "model": "m"},
            {"base_url": "u", "api_key": "k2", "model": "m"},
        ], factory=f)
        out = pool.chat([{"role": "user", "content": "x"}])
        self.assertEqual(out["content"], "rescued")
        self.assertEqual(f.calls, ["k1", "k2"])
        # 下次从成功的 key 继续（游标已移到 k2）
        out2 = pool.chat([{"role": "user", "content": "y"}])
        self.assertEqual(out2["content"], "rescued")
        self.assertEqual(f.calls[2], "k2")

    def test_non_auth_error_propagates_immediately(self):
        f = FakeFactory({"k1": LLMError("LLM 网络错误: timeout"), "k2": "unused"})
        pool = LLMPool([
            {"base_url": "u", "api_key": "k1", "model": "m"},
            {"base_url": "u", "api_key": "k2", "model": "m"},
        ], factory=f)
        with self.assertRaises(LLMError):
            pool.chat([{"role": "user", "content": "x"}])
        self.assertEqual(f.calls, ["k1"])  # 网络错误不轮转

    def test_all_keys_dead_raises_last_error(self):
        f = FakeFactory({
            "k1": LLMError("LLM HTTP 401: bad"),
            "k2": LLMError("LLM HTTP 429: quota"),
        })
        pool = LLMPool([
            {"base_url": "u", "api_key": "k1", "model": "m"},
            {"base_url": "u", "api_key": "k2", "model": "m"},
        ], factory=f)
        with self.assertRaises(LLMError):
            pool.chat([{"role": "user", "content": "x"}])
        self.assertEqual(f.calls, ["k1", "k2"])

    def test_empty_pool_rejected(self):
        with self.assertRaises(LLMError):
            LLMPool([])


class TestFactoryFromEnv(unittest.TestCase):
    def test_single_key_env(self):
        env = {"GMWS_LLM_API_KEY": "k", "GMWS_LLM_BASE_URL": "http://x/v1", "GMWS_LLM_MODEL": "m"}
        self._with_env(env, lambda: self.assertIsInstance(make_llm_from_env(), OpenAICompatLLM))

    def test_multi_key_env_with_per_key_urls(self):
        env = {
            "GMWS_LLM_API_KEYS": "k1,k2",
            "GMWS_LLM_BASE_URLS": "http://a/v1,http://b/v1",
            "GMWS_LLM_MODELS": "m1,m2",
        }
        def check():
            pool = make_llm_from_env()
            self.assertIsInstance(pool, LLMPool)
            self.assertEqual(pool.entries[0], {"base_url": "http://a/v1", "api_key": "k1", "model": "m1"})
            self.assertEqual(pool.entries[1], {"base_url": "http://b/v1", "api_key": "k2", "model": "m2"})
        self._with_env(env, check)

    def test_multi_key_env_reuses_defaults(self):
        env = {
            "GMWS_LLM_API_KEYS": "k1,k2",
            "GMWS_LLM_BASE_URL": "http://a/v1",
            "GMWS_LLM_MODEL": "m",
        }
        def check():
            pool = make_llm_from_env()
            self.assertEqual(pool.entries[1], {"base_url": "http://a/v1", "api_key": "k2", "model": "m"})
        self._with_env(env, check)

    def _with_env(self, env: dict, check) -> None:
        saved = {k: os.environ.get(k) for k in (
            "GMWS_LLM_API_KEY", "GMWS_LLM_API_KEYS", "GMWS_LLM_BASE_URL",
            "GMWS_LLM_BASE_URLS", "GMWS_LLM_MODEL", "GMWS_LLM_MODELS")}
        for k in saved:
            os.environ.pop(k, None)
        os.environ.update({k: v for k, v in env.items() if v is not None})
        try:
            check()
        finally:
            for k, v in saved.items():
                if v is None:
                    os.environ.pop(k, None)
                else:
                    os.environ[k] = v


if __name__ == "__main__":
    unittest.main()
