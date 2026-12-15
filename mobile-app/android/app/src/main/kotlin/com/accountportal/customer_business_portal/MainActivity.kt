package com.accountportal.customer_business_portal

import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.net.Uri
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

class MainActivity : FlutterActivity() {
    private val billUpiRequestCode = 0x5B71
    private var billUpiResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "subberry/upi")
            .setMethodCallHandler { call, result ->
                if (call.method == "listApps") {
                    result.success(installedUpiApps())
                    return@setMethodCallHandler
                }
                if (call.method == "appIcons") {
                    val packages = call.argument<List<String>>("packages").orEmpty().toSet()
                    result.success(upiAppIcons(packages))
                    return@setMethodCallHandler
                }
                if (call.method == "openBill") {
                    openBillUpi(call.argument<String>("url")?.let(Uri::parse), result)
                    return@setMethodCallHandler
                }
                if (call.method != "canLaunch" && call.method != "launch") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                val uri = call.argument<String>("url")?.let(Uri::parse)
                val packageName = call.argument<String>("package")
                if (uri?.scheme != "upi" || uri.encodedAuthority != "pay" ||
                    !uri.encodedPath.isNullOrEmpty() || uri.encodedFragment != null ||
                    packageName.isNullOrBlank() || packageName == this.packageName) {
                    result.success(false)
                    return@setMethodCallHandler
                }
                val intent = Intent(Intent.ACTION_VIEW, uri).setPackage(packageName)
                if (call.method == "canLaunch") {
                    result.success(intent.resolveActivity(packageManager) != null)
                    return@setMethodCallHandler
                }
                try {
                    startActivity(intent)
                    result.success(true)
                } catch (_: ActivityNotFoundException) {
                    result.success(false)
                } catch (_: SecurityException) {
                    result.success(false)
                }
            }
    }

    @Suppress("DEPRECATION")
    private fun openBillUpi(uri: Uri?, result: MethodChannel.Result) {
        if (uri?.scheme != "upi" || uri.encodedAuthority != "pay" ||
            !uri.encodedPath.isNullOrEmpty() || uri.encodedFragment != null ||
            billUpiResult != null) {
            result.success(mapOf("opened" to false))
            return
        }
        val intent = Intent(Intent.ACTION_VIEW, uri)
        if (intent.resolveActivity(packageManager) == null) {
            result.success(mapOf("opened" to false))
            return
        }
        billUpiResult = result
        try {
            startActivityForResult(Intent.createChooser(intent, "Pay with UPI"), billUpiRequestCode)
        } catch (_: ActivityNotFoundException) {
            billUpiResult = null
            result.success(mapOf("opened" to false))
        } catch (_: SecurityException) {
            billUpiResult = null
            result.success(mapOf("opened" to false))
        }
    }

    @Deprecated("Called by Android for the UPI activity result")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        if (requestCode != billUpiRequestCode) return
        val result = billUpiResult ?: return
        billUpiResult = null
        // UPI apps can return these fields as extras or as an encoded response.
        val response = runCatching { data?.getStringExtra("response") }.getOrNull()
        val query = response?.let { Uri.parse("upi://pay?" + it.trimStart('?')) }
        fun field(name: String): String? = query?.let { uri ->
            uri.queryParameterNames.firstOrNull { it.equals(name, ignoreCase = true) }
                ?.let(uri::getQueryParameter)
        } ?: runCatching { data?.getStringExtra(name) }.getOrNull()
        val status = field("Status")?.uppercase()
        val responseCode = field("responseCode")?.takeIf { it.matches(Regex("[A-Za-z0-9_-]{1,16}")) }
        result.success(mapOf(
            "opened" to true,
            "failed" to (status == "FAILURE" || status == "FAILED" || status == "DECLINED"),
            "responseCode" to responseCode,
        ))
    }

    @Suppress("DEPRECATION")
    private fun installedUpiApps(): Map<String, String> {
        val intent = Intent(Intent.ACTION_VIEW, Uri.parse("upi://pay"))
        return packageManager.queryIntentActivities(intent, PackageManager.MATCH_DEFAULT_ONLY)
            .mapNotNull { match ->
                val activity = match.activityInfo ?: return@mapNotNull null
                if (!activity.exported || activity.packageName == packageName) {
                    return@mapNotNull null
                }
                val label = activity.applicationInfo.loadLabel(packageManager).toString()
                activity.packageName to label
            }
            .sortedBy { (_, label) -> label.lowercase() }
            .toMap()
    }

    private fun upiAppIcons(packages: Set<String>): Map<String, ByteArray> =
        installedUpiApps().keys.intersect(packages).mapNotNull { packageName ->
            try {
                val icon = packageManager.getApplicationIcon(packageName)
                val size = 96
                val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
                icon.setBounds(0, 0, size, size)
                icon.draw(Canvas(bitmap))
                val png = ByteArrayOutputStream()
                bitmap.compress(Bitmap.CompressFormat.PNG, 100, png)
                packageName to png.toByteArray()
            } catch (_: PackageManager.NameNotFoundException) {
                null
            }
        }.toMap()
}
