package dev.cellpi.app

import android.content.ActivityNotFoundException
import android.content.ClipboardManager
import android.content.Intent
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.media.ExifInterface
import android.net.Uri
import android.provider.Settings
import android.speech.RecognizerIntent
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import kotlin.concurrent.thread

private const val PICK_IMAGES = 1
private const val LISTEN = 2
private const val MAX_IMAGES = 4
private const val MAX_SIDE = 1568
// Keeps the base64 form under the protocol's 1,500,000 characters.
private const val MAX_BYTES = 1_100_000

class MainActivity : FlutterActivity() {
    private var picking: MethodChannel.Result? = null
    private var listening: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.cellpi/update")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "version" -> result.success(packageManager.getPackageInfo(packageName, 0).versionName)
                    "cacheDir" -> result.success(cacheDir.path)
                    "model" -> result.success(android.os.Build.MODEL)
                    "canInstall" -> {
                        val allowed = packageManager.canRequestPackageInstalls()
                        if (!allowed) {
                            startActivity(
                                Intent(
                                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:$packageName"),
                                ),
                            )
                        }
                        result.success(allowed)
                    }
                    "install" -> {
                        val apk = File(cacheDir, "updates/cellpi.apk")
                        val uri = FileProvider.getUriForFile(this, "$packageName.updates", apk)
                        startActivity(
                            Intent(Intent.ACTION_VIEW)
                                .setDataAndType(uri, "application/vnd.android.package-archive")
                                .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION),
                        )
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.cellpi/speech")
            .setMethodCallHandler { call, result ->
                if (call.method == "listen") listen(result) else result.notImplemented()
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.cellpi/images")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "pick" -> pick(result)
                    "paste" -> {
                        val clip = getSystemService(ClipboardManager::class.java).primaryClip
                        encode((0 until (clip?.itemCount ?: 0)).mapNotNull { clip?.getItemAt(it)?.uri }.map(::reader), result)
                    }
                    "encode" -> {
                        val bytes = call.arguments as ByteArray
                        encode(listOf({ bytes }), result)
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun listen(result: MethodChannel.Result) {
        if (listening != null) return result.success(null)
        try {
            startActivityForResult(
                Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH).putExtra(
                    RecognizerIntent.EXTRA_LANGUAGE_MODEL,
                    RecognizerIntent.LANGUAGE_MODEL_FREE_FORM,
                ),
                LISTEN,
            )
            listening = result
        } catch (error: ActivityNotFoundException) {
            result.error("speech", error.message, null)
        }
    }

    private fun pick(result: MethodChannel.Result) {
        if (picking != null) return result.success(emptyList<ByteArray>())
        picking = result
        startActivityForResult(
            Intent(Intent.ACTION_GET_CONTENT)
                .setType("image/*")
                .addCategory(Intent.CATEGORY_OPENABLE)
                .putExtra(Intent.EXTRA_ALLOW_MULTIPLE, true),
            PICK_IMAGES,
        )
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode == LISTEN) {
            val heard = data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)?.firstOrNull()
            listening?.success(if (resultCode == RESULT_OK) heard else null)
            listening = null
        }
        if (requestCode != PICK_IMAGES) return
        val result = picking ?: return
        picking = null
        val clip = data?.clipData
        val uris = when {
            resultCode != RESULT_OK -> emptyList()
            clip != null -> (0 until clip.itemCount).mapNotNull { clip.getItemAt(it).uri }
            else -> listOfNotNull(data?.data)
        }
        encode(uris.map(::reader), result)
    }

    private fun reader(uri: Uri): () -> ByteArray? =
        { contentResolver.openInputStream(uri)?.use { it.readBytes() } }

    private fun encode(sources: List<() -> ByteArray?>, result: MethodChannel.Result) {
        thread {
            try {
                val images = sources.take(MAX_IMAGES).mapNotNull { read -> read()?.let(::jpeg) }
                runOnUiThread { result.success(images) }
            } catch (error: Exception) {
                runOnUiThread { result.error("image", error.message, null) }
            }
        }
    }

    private fun jpeg(bytes: ByteArray): ByteArray? {
        val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
        val longest = maxOf(options.outWidth, options.outHeight)
        if (longest <= 0) return null
        options.inJustDecodeBounds = false
        options.inSampleSize = 1
        while (longest / (options.inSampleSize * 2) >= MAX_SIDE) options.inSampleSize *= 2
        val decoded = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options) ?: return null
        val scale = minOf(1f, MAX_SIDE.toFloat() / maxOf(decoded.width, decoded.height))
        val transform = Matrix().apply {
            postScale(scale, scale)
            postRotate(rotation(bytes))
        }
        val turned = Bitmap.createBitmap(decoded, 0, 0, decoded.width, decoded.height, transform, true)
        // JPEG has no alpha: transparent areas would turn black.
        val flat = Bitmap.createBitmap(turned.width, turned.height, Bitmap.Config.ARGB_8888)
        Canvas(flat).apply {
            drawColor(Color.WHITE)
            drawBitmap(turned, 0f, 0f, null)
        }
        var quality = 85
        while (true) {
            val out = ByteArrayOutputStream()
            flat.compress(Bitmap.CompressFormat.JPEG, quality, out)
            if (out.size() <= MAX_BYTES || quality <= 25) return out.toByteArray()
            quality -= 15
        }
    }

    private fun rotation(bytes: ByteArray): Float =
        when (
            ExifInterface(ByteArrayInputStream(bytes))
                .getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)
        ) {
            ExifInterface.ORIENTATION_ROTATE_90 -> 90f
            ExifInterface.ORIENTATION_ROTATE_180 -> 180f
            ExifInterface.ORIENTATION_ROTATE_270 -> 270f
            else -> 0f
        }
}
