package com.adsorix.sdk

import java.io.Closeable
import java.io.InputStream
import java.net.InetAddress
import java.net.ServerSocket
import java.net.Socket
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.concurrent.thread

/** One request the stub ad server received. */
data class SeenRequest(val method: String, val path: String, val headers: Map<String, String>, val body: String)

/** What the stub answers. */
data class StubAnswer(val status: Int, val contentType: String = "text/plain", val body: String = "")

/**
 * A very small http server inside the test process, standing in for the ad server: the SDK talks to it exactly as it would to the real
 * one. [serve] answers `POST /v1/serve`; [frame] is the page the player loads.
 */
class StubAdServer : Closeable {
    private val socket = ServerSocket(0, 20, InetAddress.getByName("127.0.0.1"))
    val port: Int get() = socket.localPort
    val baseUrl: String get() = "http://127.0.0.1:$port"
    val requests = CopyOnWriteArrayList<SeenRequest>()

    @Volatile
    var serve: () -> StubAnswer = { StubAnswer(204) }

    @Volatile
    var frame: String = PLAYER

    /** Does the stub player claim the reward by itself a moment after it starts? (A silent one lets a test close the ad first.) */
    @Volatile
    var autoReward: Boolean = true

    init {
        thread(isDaemon = true, name = "stub-ad-server") {
            while (!socket.isClosed) {
                val client = runCatching { socket.accept() }.getOrNull() ?: break
                thread(isDaemon = true) { runCatching { handle(client) } }
            }
        }
    }

    private fun handle(client: Socket) {
        client.use { process(it) }
    }

    private fun process(client: Socket) {
        val input = client.getInputStream()
        val requestLine = readLine(input) ?: return
        val (method, target) = requestLine.split(" ").let { it[0] to it[1] }
        val headers = mutableMapOf<String, String>()
        while (true) {
            val line = readLine(input)
            if (line.isNullOrEmpty()) break
            val index = line.indexOf(':')
            headers[line.substring(0, index).trim().lowercase()] = line.substring(index + 1).trim()
        }
        val length = headers["content-length"]?.toIntOrNull() ?: 0
        val bytes = ByteArray(length)
        var read = 0
        while (read < length) {
            val count = input.read(bytes, read, length - read)
            if (count < 0) break
            read += count
        }
        val body = String(bytes, 0, read, Charsets.UTF_8)
        val path = target.substringBefore('?')
        requests += SeenRequest(method, target, headers, body)
        val answer = when {
            method == "POST" && path == "/v1/serve" -> serve()
            method == "GET" && path == "/rewarded/frame" -> StubAnswer(200, "text/html; charset=utf-8", frame.replace("AUTO_REWARD", autoReward.toString()))
            else -> StubAnswer(204)
        }
        val payload = answer.body.toByteArray(Charsets.UTF_8)
        val head = "HTTP/1.1 ${answer.status} X\r\ncontent-type: ${answer.contentType}\r\ncontent-length: ${payload.size}\r\nconnection: close\r\n\r\n"
        client.getOutputStream().apply {
            write(head.toByteArray(Charsets.US_ASCII))
            write(payload)
            flush()
        }
    }

    private fun readLine(input: InputStream): String? {
        val line = StringBuilder()
        while (true) {
            val next = input.read()
            if (next < 0) return if (line.isEmpty()) null else line.toString()
            if (next == '\n'.code) return line.toString().trimEnd('\r')
            line.append(next.toChar())
        }
    }

    /** Requests the player page made to `/record`, as their query strings. */
    fun recorded(): List<String> = requests.filter { it.path.startsWith("/record") }.map { it.path.substringAfter('?', "") }

    override fun close() = socket.close()

    companion object {
        fun rewardedAd(claim: String = "http://127.0.0.1:1/t/r/token", id: String = "ad-1", amount: Int = 50, name: String = "Coins"): String =
            """{"id":"$id","format":"video","placement":"rewarded","reward":{"name":"$name","amount":$amount,"claim":"$claim","minSeconds":5}}"""

        /**
         * The page the stub serves as the player. It keeps to the contract of the real one: `adsorixPlay(ad, meta)` is called by the app,
         * the page answers through `AdsorixNative.onEvent`. It also records what it was given, so that tests can look at it.
         */
        val PLAYER = """
            <!doctype html><html><body><p id="s">stub player</p><script>
            window.__auto = AUTO_REWARD;
            window.adsorixPlay = function (ad, meta) {
              document.getElementById('s').textContent = 'playing ' + ad.reward.amount;
              fetch('/record?device=' + encodeURIComponent(meta.device) + '&id=' + encodeURIComponent(ad.id) + '&amount=' + ad.reward.amount);
              if (window.__auto) setTimeout(function () { AdsorixNative.onEvent(JSON.stringify({ adsorix: 1, type: 'reward' })); }, 100);
            };
            window.finish = function () { AdsorixNative.onEvent(JSON.stringify({ adsorix: 1, type: 'close' })); };
            window.hostile = function () {
              AdsorixNative.onEvent('not json');
              AdsorixNative.onEvent(JSON.stringify({ type: 'rm -rf' }));
              AdsorixNative.openUrl('intent://scan/#Intent;scheme=zxing;end');
              AdsorixNative.openUrl('javascript:alert(1)');
              AdsorixNative.openUrl('file:///sdcard/secret');
            };
            </script></body></html>
        """.trimIndent()
    }
}
