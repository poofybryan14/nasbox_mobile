package be.nasbox.nasbox_mobile

import android.Manifest
import android.app.Activity
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PersistableBundle
import android.provider.DocumentsContract
import android.provider.OpenableColumns
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileInputStream
import java.io.InputStream
import java.io.OutputStream
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private val pending = mutableListOf<Uri>()
    private val io = Executors.newSingleThreadExecutor()
    private val main = Handler(Looper.getMainLooper())
    private var pickResult: MethodChannel.Result? = null
    private var createResult: MethodChannel.Result? = null
    private val outputs = HashMap<Int, Pair<Uri, OutputStream>>()
    private var nextHandle = 0

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        // Une recréation d'activité ne doit pas rejouer le même partage.
        if (savedInstanceState == null) collect(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (collect(intent)) channel?.invokeMethod("shared", null)
    }

    @Suppress("DEPRECATION")
    private fun collect(intent: Intent?): Boolean {
        if (intent == null || intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0) return false
        val uris: List<Uri> = when (intent.action) {
            Intent.ACTION_SEND -> listOfNotNull(intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM))
            Intent.ACTION_SEND_MULTIPLE ->
                intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM) ?: emptyList()
            else -> emptyList()
        }
        // Seulement des URI de contenu, et jamais nos propres fournisseurs :
        // une autre app ne doit pas pouvoir nous faire envoyer un fichier privé.
        val safe = uris.filter {
            it.scheme == "content" && it.authority?.startsWith(packageName) != true
        }
        pending.addAll(safe)
        return safe.isNotEmpty()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "nasbox/platform")
        channel!!.setMethodCallHandler { call, result ->
            when (call.method) {
                "takeShared" -> {
                    val uris = pending.toList()
                    pending.clear()
                    background(result) { uris.map { describe(it) } }
                }
                "pickFiles" -> {
                    if (pickResult != null) return@setMethodCallHandler result.success(emptyList<Any>())
                    pickResult = result
                    startActivityForResult(
                        Intent(Intent.ACTION_OPEN_DOCUMENT)
                            .addCategory(Intent.CATEGORY_OPENABLE)
                            .setType("*/*")
                            .putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true),
                        PICK)
                }
                "read" -> {
                    val uri = Uri.parse(call.argument<String>("uri"))
                    val offset = call.argument<Number>("offset")!!.toLong()
                    val length = call.argument<Int>("length")!!
                    background(result) { read(uri, offset, length) }
                }
                "create" -> {
                    if (createResult != null) return@setMethodCallHandler result.success(null)
                    createResult = result
                    startActivityForResult(
                        Intent(Intent.ACTION_CREATE_DOCUMENT)
                            .addCategory(Intent.CATEGORY_OPENABLE)
                            .setType("application/octet-stream")
                            .putExtra(Intent.EXTRA_TITLE, call.argument<String>("name")),
                        CREATE)
                }
                "write" -> {
                    val handle = call.argument<Int>("handle")!!
                    val data = call.argument<ByteArray>("data")!!
                    background(result) { outputs[handle]!!.second.write(data); null }
                }
                "close" -> {
                    val handle = call.argument<Int>("handle")!!
                    val keep = call.argument<Boolean>("keep")!!
                    background(result) {
                        outputs.remove(handle)?.let { (uri, stream) ->
                            stream.close()
                            if (!keep) DocumentsContract.deleteDocument(contentResolver, uri)
                        }
                        null
                    }
                }
                "copy" -> {
                    val clip = ClipData.newPlainText("Nasbox", call.argument<String>("text"))
                    if (call.argument<Boolean>("sensitive") == true && Build.VERSION.SDK_INT >= 24) {
                        clip.description.extras = PersistableBundle().apply {
                            putBoolean("android.content.extra.IS_SENSITIVE", true)
                        }
                    }
                    getSystemService(ClipboardManager::class.java).setPrimaryClip(clip)
                    result.success(null)
                }
                "shareText" -> {
                    val send = Intent(Intent.ACTION_SEND)
                        .setType("text/plain")
                        .putExtra(Intent.EXTRA_TEXT, call.argument<String>("text"))
                    startActivity(Intent.createChooser(send, null))
                    result.success(null)
                }
                "service" -> {
                    service(call.argument<Boolean>("active")!!)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun background(result: MethodChannel.Result, work: () -> Any?) {
        io.execute {
            try {
                val value = work()
                main.post { result.success(value) }
            } catch (e: Exception) {
                main.post { result.error("io", e.javaClass.simpleName, null) }
            }
        }
    }

    private fun describe(uri: Uri): Map<String, Any> {
        var name = "fichier"
        var size = -1L
        contentResolver.query(uri, null, null, null, null)?.use { c ->
            if (c.moveToFirst()) {
                val n = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                val s = c.getColumnIndex(OpenableColumns.SIZE)
                if (n >= 0 && !c.isNull(n)) name = c.getString(n)
                if (s >= 0 && !c.isNull(s)) size = c.getLong(s)
            }
        }
        if (size >= 0) return mapOf("uri" to uri.toString(), "name" to name, "size" to size)
        // Taille inconnue : il faut une copie locale pour l'annoncer au serveur.
        val copy = File.createTempFile("share", null, cacheDir)
        contentResolver.openInputStream(uri)!!.use { input ->
            copy.outputStream().use { input.copyTo(it) }
        }
        return mapOf("uri" to Uri.fromFile(copy).toString(), "name" to name, "size" to copy.length())
    }

    private fun read(uri: Uri, offset: Long, length: Int): ByteArray {
        if (uri.scheme == "file") {
            return FileInputStream(uri.path!!).use { it.channel.position(offset); fill(it, length) }
        }
        // Accès direct si le fournisseur donne un vrai fichier...
        try {
            contentResolver.openFileDescriptor(uri, "r")?.use { pfd ->
                FileInputStream(pfd.fileDescriptor).use {
                    it.channel.position(offset)
                    return fill(it, length)
                }
            }
        } catch (_: Exception) {
        }
        // ...sinon (flux cloud) on saute jusqu'à l'offset.
        return contentResolver.openInputStream(uri)!!.use { input ->
            var left = offset
            val scratch = ByteArray(65536)
            while (left > 0) {
                val n = input.read(scratch, 0, minOf(left, scratch.size.toLong()).toInt())
                if (n < 0) break
                left -= n
            }
            fill(input, length)
        }
    }

    private fun fill(input: InputStream, length: Int): ByteArray {
        val buffer = ByteArray(length)
        var total = 0
        while (total < length) {
            val n = input.read(buffer, total, length - total)
            if (n < 0) break
            total += n
        }
        return if (total == length) buffer else buffer.copyOf(total)
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        val ok = resultCode == Activity.RESULT_OK
        if (requestCode == PICK) {
            val result = pickResult ?: return
            pickResult = null
            val uris = mutableListOf<Uri>()
            if (ok) {
                val clip = data?.clipData
                if (clip != null) for (i in 0 until clip.itemCount) uris.add(clip.getItemAt(i).uri)
                else data?.data?.let { uris.add(it) }
            }
            background(result) { uris.map { describe(it) } }
        } else if (requestCode == CREATE) {
            val result = createResult ?: return
            createResult = null
            val uri = if (ok) data?.data else null
            if (uri == null) return result.success(null)
            background(result) {
                val handle = ++nextHandle
                outputs[handle] = uri to contentResolver.openOutputStream(uri)!!
                handle
            }
        }
    }

    private fun service(active: Boolean) {
        val intent = Intent(this, TransferService::class.java)
        try {
            if (!active) {
                stopService(intent)
                return
            }
            if (Build.VERSION.SDK_INT >= 33 &&
                checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 3)
            }
            if (Build.VERSION.SDK_INT >= 26) startForegroundService(intent) else startService(intent)
        } catch (_: Exception) {
            // Refusé en arrière-plan sur Android récent : l'envoi continue sans.
        }
    }

    private companion object {
        const val PICK = 1
        const val CREATE = 2
    }
}
