"""帧协议测试：4B 大端长度前缀 + UTF-8 JSON（三方一致的核心）。"""
import struct
import unittest

from gmws_agent.mcp_client import frame_decode, frame_encode


class TestFraming(unittest.TestCase):
    def test_roundtrip_single(self):
        buf = frame_encode({"jsonrpc": "2.0", "id": 1, "method": "tools/list"})
        msg, rest = frame_decode(buf)
        self.assertEqual(msg["method"], "tools/list")
        self.assertEqual(rest, b"")

    def test_multiple_frames_in_one_buffer(self):
        buf = frame_encode({"a": 1}) + frame_encode({"b": 2}) + frame_encode({"c": 3})
        for expected in ({"a": 1}, {"b": 2}, {"c": 3}):
            msg, rest = frame_decode(buf)
            self.assertEqual(msg, expected)
            buf = rest
        self.assertEqual(buf, b"")

    def test_partial_frame_returns_none(self):
        buf = frame_encode({"x": 1})
        head, rest = frame_decode(buf[: len(buf) - 3])
        self.assertIsNone(head)
        self.assertEqual(rest, buf[: len(buf) - 3])

    def test_unicode_payload(self):
        obj = {"text": "做一个会跳的小球 🎾"}
        msg, rest = frame_decode(frame_encode(obj))
        self.assertEqual(msg, obj)
        self.assertEqual(rest, b"")

    def test_length_prefix_is_big_endian(self):
        import json as _json

        payload = _json.dumps({"k": 1}, ensure_ascii=False).encode("utf-8")
        buf = frame_encode({"k": 1})
        self.assertEqual(buf[:4], struct.pack(">I", len(payload)))
        self.assertEqual(buf[4:], payload)

    def test_zero_length_frame_is_invalid_json(self):
        # 0 长度前缀 → 空 body（非法 JSON）；解码层抛 JSONDecodeError，
        # 服务端/客户端按 -32700 处理（见 mcp_server.gd / McpClient._recv_msg）
        import json as _json

        with self.assertRaises(_json.JSONDecodeError):
            frame_decode(struct.pack(">I", 0))


if __name__ == "__main__":
    unittest.main()
