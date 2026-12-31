package com.example.carwash_pos

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.ContentProviderOperation
import android.content.Intent
import android.content.pm.PackageManager
import android.content.res.Configuration
import android.graphics.drawable.ColorDrawable
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.provider.ContactsContract
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File

class MainActivity : FlutterActivity() {

    companion object {
        private const val CHANNEL = "com.example.carwash/whatsapp_sender"
        private const val DEVICE_CHANNEL = "com.example.carwash/device"
        private const val WHATSAPP_BUSINESS = "com.whatsapp.w4b"
        private const val WHATSAPP = "com.whatsapp"
        private const val CONTACTS_REQUEST = 4021
    }

    /// نتيجة طلب صلاحية جهات الاتصال المعلقة حتى يرد المستخدم.
    private var pendingPermissionResult: MethodChannel.Result? = null

    /// المظهر الفعلي: المحفوظ في إعدادات التطبيق، و"النظام" يتبع وضع الهاتف.
    private fun isDarkTheme(): Boolean {
        val mode = getSharedPreferences("FlutterSharedPreferences", MODE_PRIVATE)
            .getString("flutter.app_theme_mode", null)
        return when (mode) {
            "dark" -> true
            "light" -> false
            else -> (resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
                Configuration.UI_MODE_NIGHT_YES
        }
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        val dark = isDarkTheme()

        // Android 13+: شاشة البداية في المرات القادمة تتبع مظهر التطبيق
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            splashScreen.setSplashScreenTheme(
                if (dark) R.style.SplashThemeDark else R.style.SplashThemeLight
            )
        }
        super.onCreate(savedInstanceState)
        createLoyaltyChannel()
        window.setBackgroundDrawable(
            ColorDrawable(if (dark) 0xFF0E1116.toInt() else 0xFFF4F6F8.toInt())
        )
    }

    /// إشعارات اكتمال النجوم تظهر أعلى الشاشة مع صوت.
    private fun createLoyaltyChannel() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        getSystemService(NotificationManager::class.java).createNotificationChannel(
            NotificationChannel("loyalty", "العملاء المميزون", NotificationManager.IMPORTANCE_HIGH)
        )
    }

    /// تُحدّث أيقونة التطبيق عند الخروج منه (حتى لا يُغلق التطبيق أثناء الاستخدام):
    /// المظهر الفاتح ← أيقونة بخلفية بيضاء، والداكن ← بخلفية سوداء.
    override fun onStop() {
        super.onStop()
        updateLauncherIcon()
    }

    private fun updateLauncherIcon() {
        try {
            val dark = isDarkTheme()
            val light = ComponentName(this, "$packageName.LauncherLight")
            val darkAlias = ComponentName(this, "$packageName.LauncherDark")
            val (enable, disable) = if (dark) darkAlias to light else light to darkAlias
            val pm = packageManager
            if (pm.getComponentEnabledSetting(enable) == PackageManager.COMPONENT_ENABLED_STATE_ENABLED &&
                pm.getComponentEnabledSetting(disable) == PackageManager.COMPONENT_ENABLED_STATE_DISABLED
            ) {
                return
            }
            pm.setComponentEnabledSetting(
                enable,
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
                PackageManager.DONT_KILL_APP,
            )
            pm.setComponentEnabledSetting(
                disable,
                PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                PackageManager.DONT_KILL_APP,
            )
        } catch (_: Exception) {
            // الأيقونة تبقى كما هي
        }
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, DEVICE_CHANNEL)
            .setMethodCallHandler { call, result ->
                if (call.method == "info") result.success(deviceInfo()) else result.notImplemented()
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
            .setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "installedPackages" -> result.success(
                            listOf(WHATSAPP_BUSINESS, WHATSAPP).filter { isInstalled(it) }
                        )
                        "hasContactsPermission" -> result.success(hasContactsPermission())
                        "requestContactsPermission" -> requestContactsPermission(result)
                        "sendFile" -> sendFile(call, result)
                        "saveContacts" -> saveContacts(call, result)
                        "openWhatsApp" -> openWhatsApp(call, result)
                        "shareFile" -> shareFile(call, result)
                        "openChat" -> openChat(call, result)
                        else -> result.notImplemented()
                    }
                } catch (e: Exception) {
                    result.error("WHATSAPP_ERROR", e.message ?: e.toString(), null)
                }
            }
    }

    /// هوية الهاتف لربطه برمز العامل. المعرّف ثابت لهذا التطبيق حتى إعادة ضبط المصنع.
    @Suppress("HardwareIds")
    private fun deviceInfo(): Map<String, String> {
        val brand = Build.MANUFACTURER.replaceFirstChar { it.uppercase() }
        val model = if (Build.MODEL.startsWith(brand, ignoreCase = true)) Build.MODEL else "$brand ${Build.MODEL}"
        return mapOf(
            "id" to (Settings.Secure.getString(contentResolver, Settings.Secure.ANDROID_ID) ?: ""),
            "model" to model,
            "os" to "Android ${Build.VERSION.RELEASE}",
        )
    }

    // -------------------------------------------------------------------------
    // واتساب
    // -------------------------------------------------------------------------

    private fun isInstalled(packageName: String): Boolean = try {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            packageManager.getPackageInfo(packageName, PackageManager.PackageInfoFlags.of(0))
        } else {
            @Suppress("DEPRECATION")
            packageManager.getPackageInfo(packageName, 0)
        }
        true
    } catch (_: PackageManager.NameNotFoundException) {
        false
    }

    /// النسخة المختارة في الإعدادات، وإذا لم تكن مثبتة فالنسخة الأخرى (احتياطياً).
    private fun resolvePackage(preferred: String?): String? {
        val ordered = if (preferred == WHATSAPP) {
            listOf(WHATSAPP, WHATSAPP_BUSINESS)
        } else {
            listOf(WHATSAPP_BUSINESS, WHATSAPP)
        }
        return ordered.firstOrNull { isInstalled(it) }
    }

    /// يفتح محادثة العميل في واتساب مع ملف مرفق (فاتورة PDF أو صورة عرض) — يضغط الموظف إرسال.
    ///
    /// للأرقام الجديدة (غير المحفوظة سابقاً): يُحفظ الرقم باسم `Carwash - رقم السيارة`، ثم تُفتح
    /// المحادثة أولاً لتهيئتها، وبعد 1.2 ثانية يُرسل المرفق إليها عبر `jid`.
    private fun sendFile(call: MethodCall, result: MethodChannel.Result) {
        val filePath = call.argument<String>("filePath")
        val phone = digits(call.argument<String>("phone"))
        val contactName = call.argument<String>("contactName") ?: "Carwash"
        val caption = call.argument<String>("caption") ?: ""
        val mimeType = call.argument<String>("mimeType") ?: "application/pdf"
        val preferred = call.argument<String>("preferredPackage")

        if (filePath.isNullOrEmpty() || phone.isEmpty()) {
            result.error("INVALID_ARGS", "filePath and phone are required", null)
            return
        }
        val file = File(filePath)
        if (!file.exists()) {
            result.error("FILE_NOT_FOUND", "File not found: $filePath", null)
            return
        }
        val packageName = resolvePackage(preferred)
        if (packageName == null) {
            result.error("WHATSAPP_NOT_INSTALLED", "WhatsApp is not installed", null)
            return
        }

        val existedBefore = hasContactsPermission() && contactExists(phone)
        val contactSaved = existedBefore || saveContactIfMissing(phone, contactName)
        val uri = FileProvider.getUriForFile(
            this,
            "${applicationContext.packageName}.whatsapp_files",
            file,
        )
        grantUriPermission(packageName, uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)

        val sendIntent = Intent(Intent.ACTION_SEND).apply {
            type = mimeType
            putExtra(Intent.EXTRA_STREAM, uri)
            if (caption.isNotEmpty()) putExtra(Intent.EXTRA_TEXT, caption)
            putExtra("jid", "$phone@s.whatsapp.net")
            setPackage(packageName)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }

        try {
            if (!existedBefore) {
                // رقم جديد: تهيئة المحادثة أولاً ثم إرسال المرفق إليها
                startActivity(
                    Intent(Intent.ACTION_VIEW, Uri.parse("whatsapp://send?phone=$phone"))
                        .setPackage(packageName),
                )
                Handler(Looper.getMainLooper()).postDelayed({
                    try {
                        startActivity(sendIntent)
                    } catch (_: Exception) {
                        // المحادثة مفتوحة على الأقل، ويمكن إعادة الإرسال من التطبيق
                    }
                }, 1200)
            } else {
                startActivity(sendIntent)
            }
            result.success(
                mapOf(
                    "package" to packageName,
                    "contactSaved" to contactSaved,
                    "primed" to !existedBefore,
                ),
            )
        } catch (e: ActivityNotFoundException) {
            result.error("WHATSAPP_NOT_INSTALLED", e.message ?: "WhatsApp not found", null)
        }
    }

    /// حفظ عدة أرقام دفعة واحدة في جهات الاتصال (لإضافتهم لمجتمع واتساب). يعيد عدد المحفوظين.
    private fun saveContacts(call: MethodCall, result: MethodChannel.Result) {
        val contacts = call.argument<List<Map<String, String>>>("contacts") ?: emptyList()
        if (!hasContactsPermission()) {
            result.error("NO_PERMISSION", "Contacts permission is required", null)
            return
        }
        var saved = 0
        for (contact in contacts) {
            val phone = digits(contact["phone"])
            val name = contact["name"] ?: "Carwash"
            if (phone.isNotEmpty() && saveContactIfMissing(phone, name)) saved++
        }
        result.success(saved)
    }

    /// يفتح تطبيق واتساب المختار على شاشته الرئيسية.
    private fun openWhatsApp(call: MethodCall, result: MethodChannel.Result) {
        val packageName = resolvePackage(call.argument<String>("preferredPackage"))
        val intent = packageName?.let { packageManager.getLaunchIntentForPackage(it) }
        if (intent == null) {
            result.error("WHATSAPP_NOT_INSTALLED", "WhatsApp is not installed", null)
            return
        }
        startActivity(intent)
        result.success(mapOf("package" to packageName))
    }

    /// مشاركة ملف من المجلد المؤقت (مثل تقرير الإكسل CSV) عبر FileProvider.
    private fun shareFile(call: MethodCall, result: MethodChannel.Result) {
        val filePath = call.argument<String>("filePath")
        val mimeType = call.argument<String>("mimeType") ?: "text/csv"
        val title = call.argument<String>("title") ?: ""
        val file = filePath?.let { File(it) }
        if (file == null || !file.exists()) {
            result.error("FILE_NOT_FOUND", "File not found: $filePath", null)
            return
        }
        val uri = FileProvider.getUriForFile(
            this,
            "${applicationContext.packageName}.whatsapp_files",
            file,
        )
        val intent = Intent(Intent.ACTION_SEND).apply {
            type = mimeType
            putExtra(Intent.EXTRA_STREAM, uri)
            putExtra(Intent.EXTRA_SUBJECT, title)
            addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        startActivity(Intent.createChooser(intent, title))
        result.success(true)
    }

    /// يفتح محادثة العميل مع نص جاهز (لإعلانات العملاء).
    private fun openChat(call: MethodCall, result: MethodChannel.Result) {
        val phone = digits(call.argument<String>("phone"))
        val text = call.argument<String>("text") ?: ""
        val packageName = resolvePackage(call.argument<String>("preferredPackage"))
        if (phone.isEmpty()) {
            result.error("INVALID_ARGS", "phone is required", null)
            return
        }
        if (packageName == null) {
            result.error("WHATSAPP_NOT_INSTALLED", "WhatsApp is not installed", null)
            return
        }
        val uri = Uri.parse("whatsapp://send?phone=$phone&text=${Uri.encode(text)}")
        val intent = Intent(Intent.ACTION_VIEW, uri).setPackage(packageName)
        try {
            startActivity(intent)
            result.success(mapOf("package" to packageName))
        } catch (e: ActivityNotFoundException) {
            result.error("WHATSAPP_NOT_INSTALLED", e.message ?: "WhatsApp not found", null)
        }
    }

    private fun digits(value: String?): String = value?.filter { it.isDigit() } ?: ""

    // -------------------------------------------------------------------------
    // جهات الاتصال
    // -------------------------------------------------------------------------

    private fun hasContactsPermission(): Boolean =
        ContextCompat.checkSelfPermission(this, Manifest.permission.READ_CONTACTS) ==
            PackageManager.PERMISSION_GRANTED &&
            ContextCompat.checkSelfPermission(this, Manifest.permission.WRITE_CONTACTS) ==
            PackageManager.PERMISSION_GRANTED

    private fun requestContactsPermission(result: MethodChannel.Result) {
        if (hasContactsPermission()) {
            result.success(true)
            return
        }
        pendingPermissionResult?.success(false)
        pendingPermissionResult = result
        ActivityCompat.requestPermissions(
            this,
            arrayOf(Manifest.permission.READ_CONTACTS, Manifest.permission.WRITE_CONTACTS),
            CONTACTS_REQUEST,
        )
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray,
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != CONTACTS_REQUEST) return
        val granted = grantResults.isNotEmpty() &&
            grantResults.all { it == PackageManager.PERMISSION_GRANTED }
        pendingPermissionResult?.success(granted)
        pendingPermissionResult = null
    }

    /// يحفظ رقم العميل في جهات الاتصال بالخلفية إذا لم يكن محفوظاً. يعيد true إذا أصبح محفوظاً.
    private fun saveContactIfMissing(phone: String, name: String): Boolean {
        if (!hasContactsPermission()) return false
        return try {
            if (contactExists(phone)) return true
            val ops = arrayListOf(
                ContentProviderOperation.newInsert(ContactsContract.RawContacts.CONTENT_URI)
                    .withValue(ContactsContract.RawContacts.ACCOUNT_TYPE, null)
                    .withValue(ContactsContract.RawContacts.ACCOUNT_NAME, null)
                    .build(),
                ContentProviderOperation.newInsert(ContactsContract.Data.CONTENT_URI)
                    .withValueBackReference(ContactsContract.Data.RAW_CONTACT_ID, 0)
                    .withValue(
                        ContactsContract.Data.MIMETYPE,
                        ContactsContract.CommonDataKinds.StructuredName.CONTENT_ITEM_TYPE,
                    )
                    .withValue(
                        ContactsContract.CommonDataKinds.StructuredName.DISPLAY_NAME,
                        name,
                    )
                    .build(),
                ContentProviderOperation.newInsert(ContactsContract.Data.CONTENT_URI)
                    .withValueBackReference(ContactsContract.Data.RAW_CONTACT_ID, 0)
                    .withValue(
                        ContactsContract.Data.MIMETYPE,
                        ContactsContract.CommonDataKinds.Phone.CONTENT_ITEM_TYPE,
                    )
                    .withValue(ContactsContract.CommonDataKinds.Phone.NUMBER, "+$phone")
                    .withValue(
                        ContactsContract.CommonDataKinds.Phone.TYPE,
                        ContactsContract.CommonDataKinds.Phone.TYPE_MOBILE,
                    )
                    .build(),
            )
            contentResolver.applyBatch(ContactsContract.AUTHORITY, ops)
            true
        } catch (_: Exception) {
            false
        }
    }

    private fun contactExists(phone: String): Boolean {
        val uri = Uri.withAppendedPath(
            ContactsContract.PhoneLookup.CONTENT_FILTER_URI,
            Uri.encode("+$phone"),
        )
        contentResolver.query(
            uri,
            arrayOf(ContactsContract.PhoneLookup._ID),
            null,
            null,
            null,
        )?.use { cursor -> return cursor.count > 0 }
        return false
    }
}
