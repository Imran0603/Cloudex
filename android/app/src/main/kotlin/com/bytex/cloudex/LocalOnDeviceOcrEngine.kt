package com.bytex.cloudex

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.pdf.PdfRenderer
import android.os.Handler
import android.os.Looper
import android.os.ParcelFileDescriptor
import com.google.android.gms.tasks.Tasks
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/**
 * 100% Offline On-Device OCR Engine powered by Google ML Kit Text Recognition
 * + Android PdfRenderer.
 *
 * Allows Local AI (Offline) to read text from:
 * - Any image / screenshot / receipt / book photo (`ocrImage`)
 * - Scanned image-only PDFs (`ocrPdf`, rendering up to 3 pages offline)
 */
object LocalOnDeviceOcrEngine {
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())

    fun ocrImage(
        context: Context,
        imagePath: String,
        result: MethodChannel.Result
    ) {
        executor.execute {
            try {
                val file = File(imagePath.trim())
                if (!file.exists() || !file.isFile) {
                    mainHandler.post { result.success("") }
                    return@execute
                }
                val bitmap = decodeScaledBitmap(file.absolutePath, maxDim = 1800)
                if (bitmap == null) {
                    mainHandler.post { result.success("") }
                    return@execute
                }
                val text = try {
                    recognizeBitmap(bitmap)
                } finally {
                    bitmap.recycle()
                }
                mainHandler.post { result.success(text.trim()) }
            } catch (e: Throwable) {
                mainHandler.post {
                    result.error(
                        "LOCAL_OCR_IMAGE_ERROR",
                        e.message ?: "Offline image OCR failed.",
                        null
                    )
                }
            }
        }
    }

    fun ocrPdf(
        context: Context,
        pdfPath: String,
        maxPages: Int,
        result: MethodChannel.Result
    ) {
        executor.execute {
            try {
                val file = File(pdfPath.trim())
                if (!file.exists() || !file.isFile) {
                    mainHandler.post { result.success("") }
                    return@execute
                }
                val sb = StringBuilder()
                val pfd = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
                pfd.use { fd ->
                    val renderer = PdfRenderer(fd)
                    renderer.use { pdf ->
                        val limit = minOf(pdf.pageCount, maxPages.coerceIn(1, 4))
                        for (i in 0 until limit) {
                            val page = pdf.openPage(i)
                            page.use { p ->
                                val scale = minOf(2.0f, 1400f / maxOf(p.width, p.height, 1))
                                val w = (p.width * scale).toInt().coerceIn(320, 1600)
                                val h = (p.height * scale).toInt().coerceIn(320, 2200)
                                val bmp = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888)
                                try {
                                    val canvas = Canvas(bmp)
                                    canvas.drawColor(Color.WHITE)
                                    p.render(bmp, null, null, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
                                    val pageText = recognizeBitmap(bmp).trim()
                                    if (pageText.isNotEmpty()) {
                                        if (sb.isNotEmpty()) sb.append("\n\n")
                                        sb.append("--- Halaman ${i + 1} ---\n")
                                        sb.append(pageText)
                                    }
                                } finally {
                                    bmp.recycle()
                                }
                            }
                        }
                    }
                }
                mainHandler.post { result.success(sb.toString().trim()) }
            } catch (e: Throwable) {
                mainHandler.post {
                    result.error(
                        "LOCAL_OCR_PDF_ERROR",
                        e.message ?: "Offline PDF OCR failed.",
                        null
                    )
                }
            }
        }
    }

    private fun recognizeBitmap(bitmap: Bitmap): String {
        val recognizer = TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
        return try {
            val input = InputImage.fromBitmap(bitmap, 0)
            val visionText = Tasks.await(
                recognizer.process(input),
                30,
                java.util.concurrent.TimeUnit.SECONDS
            )
            visionText.text ?: ""
        } finally {
            try {
                recognizer.close()
            } catch (_: Throwable) {
            }
        }
    }

    private fun decodeScaledBitmap(path: String, maxDim: Int): Bitmap? {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFile(path, bounds)
        val w = bounds.outWidth
        val h = bounds.outHeight
        if (w <= 0 || h <= 0) return null
        var sample = 1
        while (w / sample > maxDim || h / sample > maxDim) {
            sample *= 2
        }
        val opts = BitmapFactory.Options().apply { inSampleSize = sample }
        return BitmapFactory.decodeFile(path, opts)
    }
}
