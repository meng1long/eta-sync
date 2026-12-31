package io.github.etasync;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Intent;
import android.content.SharedPreferences;
import android.content.res.ColorStateList;
import android.graphics.Color;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.graphics.drawable.StateListDrawable;
import android.net.Uri;
import android.os.Bundle;
import android.text.Editable;
import android.text.TextUtils;
import android.text.SpannableString;
import android.text.TextWatcher;
import android.text.style.UnderlineSpan;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.Button;
import android.widget.CheckBox;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.RadioButton;
import android.widget.RadioGroup;
import android.widget.ScrollView;
import android.widget.TextView;
import android.widget.Toast;

import java.io.BufferedReader;
import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.InputStreamReader;
import java.io.OutputStream;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Collections;
import java.util.Date;
import java.util.HashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;

public class MainActivity extends Activity {

    private static final String SYNC_SCRIPT = "sh /data/local/tmp/eta_sync.sh";
    private static final String BACKUP_DIR = "/sdcard/Download/EtaSyncBackup";
    private static final String NATIVE_PKG = "io.github.mangi.eta";
    private static final String NATIVE_SIZE_HINT = "586M";
    private static final String NATIVE_DB_SIZE = "614977536";
    private static final String NS = "/data/adb/ksu/bin/busybox nsenter -t 1 -m";
    private static final String SIZE_SCRIPT = "/data/user/0/io.github.etasync/files/eta_src_sizes.sh";
    private static final String SQLITE = "/data/local/tmp/eta_migrate_sqlite3";
    private static final String DB_SUFFIX = "/databases/eta.db";
    private static final String SQL = "SELECT id,title,updated_at FROM conversations ORDER BY updated_at DESC LIMIT 200;";
    private static final String PREFS = "eta_sync_ui";
    // ---- 内置组件自释放（APK assets → /data/local/tmp）----
    private static final String BOOT_SCRIPT = "/data/local/tmp/eta_sync.sh";
    private static final String BOOT_SQLITE = "/data/local/tmp/eta_migrate_sqlite3";
    private static final String BOOT_BUSYBOX = "/data/adb/ksu/bin/busybox";
    private static final String BOOT_MARKER = "/data/local/tmp/.etasync_bootstrapped_v1";
    private static final String BOOT_ASSET_SCRIPT = "eta_sync.sh";
    private static final String BOOT_ASSET_SQLITE = "eta_migrate_sqlite3";
    private static final String[] BUSYBOX_CANDIDATES = new String[]{
            "/data/adb/ksu/bin/busybox",
            "/data/adb/magisk/busybox",
            "/data/adb/magisk/bin/busybox",
            "/system/xbin/busybox",
            "/system/bin/busybox"
    };
    private static final String C_BG = "#F5F6F8";
    private static final String C_CARD = "#FFFFFF";
    private static final String C_PRIMARY = "#2E7D32";
    private static final String C_PRIMARY_DARK = "#1B5E20";
    private static final String C_PRIMARY_SOFT = "#E8F5E9";
    private static final String C_PRIMARY_BORDER = "#A5D6A7";
    private static final String C_TEXT = "#1F2328";
    private static final String C_SUB = "#666E78";
    private static final String C_MUTED = "#8A929C";
    private static final String C_DIVIDER = "#ECEFF2";
    private static final String C_DANGER = "#C62828";
    private static final String C_HEADER_1 = "#D3EBD4";
    private static final String C_HEADER_2 = "#F6FBF6";
    private static final String C_INSET = "#F8F9FB";
    private static final String C_INSET_BORDER = "#E4E9EC";
    private static final String C_LOG_BG = "#232D35";
    private static final String C_LOG_TEXT = "#E8EDF2";
    private static final String C_SHADOW = "#14000000";
    private static final String SYNC_LOG = "/data/local/tmp/eta_sync.log";
    private static final String REPO_URL = "https://github.com/meng1long/eta-sync";
    private static final String KEY_CHAT = "opt_chat";
    private static final String KEY_SKILLS = "opt_skills_memory";
    private static final String KEY_TERMINAL = "opt_terminal";
    private static final String KEY_MODELS = "opt_models";
    private static final String KEY_CHAT_IDS = "chat_ids";
    private static final String KEY_PKG_TARGETS = "pkg_targets";
    private static final String KEY_SRC_PKG = "src_pkg";
    private static final String KEY_SRC_BACKUP = "src_backup";
    private static final String BK_SRC_DIR = "/data/local/tmp/eta_sync_bk_src";
    private static final String BK_SRC_DB = BK_SRC_DIR + "/databases/eta.db";

    private TextView resultView;
    private ScrollView resultScroll;
    private Button syncButton;
    private Button selectAllButton;
    private Button clearAllButton;
    private Button refreshButton;
    private Button refreshPkgButton;
    private Button viewChatButton;
    private Button exportBackupButton;
    private Button importBackupButton;
    private TextView backupStatusView;
    private TextView chatCountView;
    private EditText searchView;
    private CheckBox chatOption;
    private CheckBox skillsMemoryOption;
    private CheckBox terminalOption;
    private CheckBox modelsOption;
    private TextView pkgListStatus;
    private LinearLayout pkgList;
    private Button srcSelectButton;
    private TextView srcStatusView;
    private String srcPkg = NATIVE_PKG;
    // 非空表示当前源是「已导入备份」归档路径；空表示普通包名源
    private String srcBackupFile = "";
    // 备份解包/就绪状态，避免 UI 线程阻塞
    private volatile boolean bkPrepareBusy = false;
    private String bkPreparedPath = "";
    // 备份源是否已就绪（BK_SRC_DB 已解包且量级相符），用于源状态行标记与一次性校验勾选
    private volatile String bkSourceReady = "";
    private String lastSrcStatusText = "";
    private TextView chatListStatus;
    private LinearLayout chatList;
    private final List<CheckBox> pkgBoxes = new ArrayList<>();
    private final List<String[]> pkgRows = new ArrayList<>();
    private final Set<String> selectedPkgs = new HashSet<>();
    private boolean hasPkgPref = false;
    private boolean loadingPkgs = false;
    private final List<CheckBox> chatBoxes = new ArrayList<>();
    private final List<String[]> allRows = new ArrayList<>();
    private final Set<String> selectedChatIds = new HashSet<>();
    private Set<String> activeSelected = selectedChatIds;
    private boolean loadingChats = false;
    private String loadingChatsPkg = "";
    private String loadingChatsBk = "";
    private int chatLoadGen = 0;
    // 最近一次按当前源库校验过的会话集合（空集合表示当前源无对话数据）
    private Set<String> chatValidIds = new HashSet<>();
    // 有源切换/已设初始值时忽略视图初始回放，避免保存期间被改写
    private boolean chatObserved = false;
    private boolean chatSourceResolved = false;
    private boolean chatHasData = false;
    private boolean chatDisabled = false;
    private boolean syncing = false;
    private SharedPreferences prefs;
    // 动态源体积（字节），-1 表示尚未测到
    private long sizeDbBytes = -1L;
    private long sizeChatBytes = -1L;
    private long sizeModelBytes = -1L;
    private long sizeSkillsTreeBytes = -1L;
    private long sizeMemoryTreeBytes = -1L;
    private long sizeMemoryExtraBytes = -1L;
    private long sizeRootfsBytes = -1L;
    private String sizeLoadedPkg = "";

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        prefs = getSharedPreferences(PREFS, MODE_PRIVATE);

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setBackgroundColor(Color.parseColor(C_BG));
        root.setPadding(dp(12), dp(10), dp(12), dp(10));

        // 上半区全部装进一个可滚动容器，避免内容变多时把「立即同步」和日志区挤出屏幕
        LinearLayout topArea = new LinearLayout(this);
        topArea.setOrientation(LinearLayout.VERTICAL);
        topArea.setPadding(0, 0, 0, dp(4));
        ScrollView topScroll = new ScrollView(this);
        topScroll.setFillViewport(true);
        topScroll.addView(topArea, new ScrollView.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        topScroll.setLayoutParams(new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, 0, 1.0f));
        root.addView(topScroll);

        LinearLayout header = new LinearLayout(this);
        header.setOrientation(LinearLayout.VERTICAL);
        GradientDrawable headerBg = new GradientDrawable(GradientDrawable.Orientation.BL_TR,
                new int[]{Color.parseColor(C_HEADER_1), Color.parseColor(C_HEADER_2)});
        headerBg.setCornerRadius(dp(18));
        headerBg.setStroke(dp(1), Color.parseColor(C_PRIMARY_BORDER));
        header.setBackgroundDrawable(headerBg);
        header.setPadding(dp(16), dp(12), dp(16), dp(12));

        LinearLayout titleRow = new LinearLayout(this);
        titleRow.setOrientation(LinearLayout.HORIZONTAL);
        titleRow.setGravity(Gravity.CENTER_VERTICAL);
        TextView title = new TextView(this);
        title.setText("Eta 数据同步");
        title.setTextSize(22f);
        title.setTypeface(Typeface.DEFAULT_BOLD);
        title.setTextColor(Color.parseColor(C_PRIMARY_DARK));
        title.setGravity(Gravity.CENTER_VERTICAL);
        titleRow.addView(title, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        TextView badge = new TextView(this);
        badge.setText("本地同步 · 已就绪");
        badge.setTextSize(11f);
        badge.setTypeface(Typeface.DEFAULT_BOLD);
        badge.setTextColor(Color.parseColor(C_PRIMARY));
        badge.setBackgroundDrawable(roundDrawable(C_CARD, dp(10), dp(1), C_PRIMARY_BORDER));
        badge.setPadding(dp(10), dp(3), dp(10), dp(3));
        titleRow.addView(badge, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        Button aboutButton = smallButton("关于");
        aboutButton.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                showAboutDialog();
            }
        });
        LinearLayout.LayoutParams aboutParams = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        aboutParams.leftMargin = dp(8);
        titleRow.addView(aboutButton, aboutParams);
        header.addView(titleRow);

        TextView hint = new TextView(this);
        hint.setText("勾选要同步的内容，选择会话后点击「立即同步」。首次运行会弹出 KernelSU 授权请求，请选择「允许」。");
        hint.setTextSize(12f);
        hint.setLineSpacing(dp(1), 1.15f);
        hint.setTextColor(Color.parseColor(C_SUB));
        hint.setPadding(0, dp(6), 0, 0);
        header.addView(hint);

        LinearLayout.LayoutParams headerParams = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        headerParams.bottomMargin = dp(10);
        topArea.addView(header, headerParams);

        LinearLayout options = card();
        options.addView(sectionLabel("同步内容", "勾选本次需要同步的数据项"));
        LinearLayout chatRow = new LinearLayout(this);
        chatRow.setOrientation(LinearLayout.HORIZONTAL);
        chatRow.setGravity(Gravity.CENTER_VERTICAL);
        chatOption = optionBox("对话", prefs.getBoolean(KEY_CHAT, true));
        chatOption.setLayoutParams(new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        viewChatButton = smallButton("查看对话");
        viewChatButton.setVisibility(chatOption.isChecked() ? View.VISIBLE : View.GONE);
        chatRow.addView(chatOption);
        chatRow.addView(viewChatButton, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        options.addView(withDivider(chatRow));
        chatCountView = new TextView(this);
        chatCountView.setTextSize(12f);
        chatCountView.setTextColor(Color.parseColor(C_SUB));
        chatCountView.setPadding(dp(30), 0, 0, dp(6));
        options.addView(chatCountView);
        skillsMemoryOption = optionBox("技能与记忆", prefs.getBoolean(KEY_SKILLS, false));
        terminalOption = optionBox("工具终端", prefs.getBoolean(KEY_TERMINAL, false));
        modelsOption = optionBox("模型", prefs.getBoolean(KEY_MODELS, false));
        options.addView(withDivider(skillsMemoryOption));
        options.addView(withDivider(terminalOption));
        options.addView(modelsOption);
        topArea.addView(options, cardParams());

        LinearLayout pkgCard = card();
        pkgCard.addView(sectionLabel("改版 Eta 包（识别结果）", "选择目标安装包，源包决定原始备份来源"));

        LinearLayout pkgActionRow = new LinearLayout(this);
        pkgActionRow.setOrientation(LinearLayout.HORIZONTAL);
        pkgActionRow.setGravity(Gravity.CENTER_VERTICAL);
        pkgActionRow.setPadding(0, 0, 0, dp(6));
        pkgListStatus = new TextView(this);
        pkgListStatus.setText("正在识别改版包…");
        pkgListStatus.setTextSize(12f);
        pkgListStatus.setGravity(Gravity.CENTER_VERTICAL);
        pkgListStatus.setTextColor(Color.parseColor(C_MUTED));
        pkgListStatus.setEllipsize(null);
        pkgListStatus.setSingleLine(false);
        pkgListStatus.setMaxLines(3);
        pkgActionRow.addView(pkgListStatus, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        refreshPkgButton = smallButton("刷新识别");
        pkgActionRow.addView(refreshPkgButton, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        pkgCard.addView(withDivider(pkgActionRow));

        LinearLayout srcRow = new LinearLayout(this);
        srcRow.setOrientation(LinearLayout.HORIZONTAL);
        srcRow.setGravity(Gravity.CENTER_VERTICAL);
        srcRow.setPadding(0, 0, 0, dp(6));
        srcStatusView = new TextView(this);
        srcStatusView.setTextSize(12f);
        srcStatusView.setGravity(Gravity.CENTER_VERTICAL);
        srcStatusView.setTextColor(Color.parseColor(C_TEXT));
        srcStatusView.setEllipsize(null);
        srcStatusView.setSingleLine(false);
        srcStatusView.setMaxLines(3);
        srcRow.addView(srcStatusView, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        srcSelectButton = smallButton("选择源");
        srcRow.addView(srcSelectButton, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        pkgCard.addView(withDivider(srcRow));
        updateSrcStatus();

        pkgList = new LinearLayout(this);
        pkgList.setOrientation(LinearLayout.VERTICAL);
        // 包列表随内容撑开，外层 topScroll 已可整体滚动，不再用内层固定高度裁断条目
        pkgCard.addView(withDivider(pkgList));
        topArea.addView(pkgCard, cardParams());

        LinearLayout backupCard = card();
        backupCard.addView(sectionLabel("备份与恢复", "导出当前数据或导入已有备份"));
        LinearLayout backupRow = new LinearLayout(this);
        backupRow.setOrientation(LinearLayout.HORIZONTAL);
        backupRow.setGravity(Gravity.CENTER_VERTICAL);
        exportBackupButton = smallButton("导出备份");
        importBackupButton = smallButton("导入备份");
        LinearLayout.LayoutParams importParams = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        importParams.leftMargin = dp(8);
        backupRow.addView(exportBackupButton, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        backupRow.addView(importBackupButton, importParams);
        backupCard.addView(backupRow);
        backupStatusView = new TextView(this);
        backupStatusView.setText("备份目录: " + BACKUP_DIR);
        backupStatusView.setTextSize(11f);
        backupStatusView.setTextColor(Color.parseColor(C_MUTED));
        backupStatusView.setPadding(0, dp(8), 0, 0);
        backupStatusView.setLineSpacing(dp(1), 1.1f);
        backupCard.addView(backupStatusView);
        topArea.addView(backupCard, cardParams());

        syncButton = new Button(this);
        syncButton.setText("立即同步");
        syncButton.setTextSize(16f);
        syncButton.setTypeface(Typeface.DEFAULT_BOLD);
        syncButton.setTextColor(Color.WHITE);
        syncButton.setAllCaps(false);
        syncButton.setBackgroundDrawable(primaryButtonDrawable());
        syncButton.setPadding(0, dp(10), 0, dp(10));
        syncButton.setStateListAnimator(null);
        syncButton.setElevation(dp(2));
        LinearLayout.LayoutParams syncParams = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(52));
        syncParams.topMargin = dp(6);
        syncButton.setLayoutParams(syncParams);
        root.addView(syncButton, syncParams);

        resultView = new TextView(this);
        resultView.setText("勾选选项后点击下方按钮开始同步。");
        resultView.setTextSize(12f);
        resultView.setLineSpacing(dp(2), 1.1f);
        resultView.setTextColor(Color.parseColor(C_LOG_TEXT));
        resultView.setTypeface(Typeface.MONOSPACE);
        resultView.setBackgroundColor(Color.parseColor(C_LOG_BG));
        resultView.setPadding(dp(14), dp(14), dp(14), dp(14));
        resultView.setTextIsSelectable(true);

        resultScroll = new ScrollView(this);
        resultScroll.setBackgroundDrawable(roundDrawable(C_LOG_BG, dp(16), dp(1), "#1B232A"));
        resultScroll.setElevation(dp(2));
        resultScroll.addView(resultView, new ScrollView.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        // 结果日志区固定 200dp（约 700px），独立滚动；topScroll 用剩余空间滚动承载三张卡片
        LinearLayout.LayoutParams resultParams = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(200));
        resultParams.topMargin = dp(8);
        resultScroll.setLayoutParams(resultParams);
        resultScroll.setMinimumHeight(dp(200));
        root.addView(resultScroll, resultParams);

        setContentView(root);

        selectedChatIds.addAll(prefs.getStringSet(KEY_CHAT_IDS, new HashSet<String>()));
        srcPkg = prefs.getString(KEY_SRC_PKG, NATIVE_PKG);
        if (TextUtils.isEmpty(srcPkg)) srcPkg = NATIVE_PKG;
        srcBackupFile = prefs.getString(KEY_SRC_BACKUP, "");
        if (srcBackupFile == null) srcBackupFile = "";
        String savedPkgs = prefs.getString(KEY_PKG_TARGETS, null);
        hasPkgPref = savedPkgs != null;
        if (savedPkgs != null) {
            for (String p : savedPkgs.split(",")) {
                p = p.trim();
                if (!p.isEmpty()) selectedPkgs.add(p);
            }
        }
        chatOption.setOnCheckedChangeListener((b, c) -> {
            if (chatDisabled) {
                if (c) {
                    b.setChecked(false);
                    if (resultView != null) resultView.setText("当前源无对话数据");
                }
                return;
            }
            if (chatObserved) {
                if (viewChatButton != null) viewChatButton.setVisibility(c ? View.VISIBLE : View.GONE);
                saveOptions();
                if (!chatHasData || !chatSourceResolved) loadConversations();
            }
        });
        chatOption.setOnLongClickListener(v -> {
            if (chatDisabled && resultView != null) resultView.setText("当前源无对话数据");
            return true;
        });
        viewChatButton.setOnClickListener(v -> showChatPicker());
        skillsMemoryOption.setOnCheckedChangeListener((b, c) -> saveOptions());
        terminalOption.setOnCheckedChangeListener((b, c) -> saveOptions());
        modelsOption.setOnCheckedChangeListener((b, c) -> saveOptions());
        refreshPkgButton.setOnClickListener(v -> loadPackages());
        srcSelectButton.setOnClickListener(v -> showSrcPicker());
        syncButton.setOnClickListener(v -> startSync());
        exportBackupButton.setOnClickListener(v -> showExportBackupDialog());
        importBackupButton.setOnClickListener(v -> showImportBackupDialog());

        loadLastLog();
        updateChatCount();
        loadSourceSizes();
        chatObserved = true;
        // 首次启动自动释放内置组件（eta_sync.sh / sqlite3 / busybox 链接），
        // 完成后在回调里再触发 loadPackages() 与 loadConversations()，避免与这里重复竞态。
        bootstrapOnFirstRun();
    }

    // ============ 内置组件自释放 ============
    // 目标：只装一个 APK 即可用。APK assets 里带 eta_sync.sh 与 eta_migrate_sqlite3，
    // 首次启动复制到 App 私有目录，再经 su -c 落到 /data/local/tmp 并 chmod 755；
    // 同时保证 /data/adb/ksu/bin/busybox 可用（busybox nsenter 供脚本用）。
    private void bootstrapOnFirstRun() {
        new Thread(() -> {
            boolean ok = false;
            String detail = "";
            try {
                ok = doBootstrap();
                detail = ok ? "" : "（详细见上式输出）";
            } catch (Throwable t) {
                ok = false;
                detail = " " + t.toString();
            }
            final boolean bok = ok;
            final String bdetail = detail;
            runOnUiThread(() -> {
                if (bok) {
                    appendLogLine("内置组件已自动释放到 /data/local/tmp");
                } else {
                    appendLogLine("内置组件释放失败，请确认已授予 Root 权限" + bdetail);
                }
                loadPackages();
                loadConversations();
            });
        }, "eta-bootstrap").start();
    }

    /** 返回 true 表示最终组件就绪。任一环节失败返回 false。 */
    private boolean doBootstrap() {
        // 1) 三件套是否已就位且可用
        final boolean scriptOk = sizeOfFile(BOOT_SCRIPT) > 0;
        final boolean sqliteOk = sizeOfFile(BOOT_SQLITE) > 0;
        final String usableBusybox = findUsableBusybox();
        if (scriptOk && sqliteOk && usableBusybox != null) {
            runOnUiThread(() -> { appendLogLine("内置组件已就绪（eta_sync.sh / sqlite3 / busybox 均在位）"); });

            return true;
        }

        // 2) 从 APK assets 解出到 App 私有目录
        final File privScript = new File(getFilesDir(), BOOT_ASSET_SCRIPT);
        final File privSqlite = new File(getFilesDir(), BOOT_ASSET_SQLITE);
        try {
            copyAssetToFile(BOOT_ASSET_SCRIPT, privScript);
            copyAssetToFile(BOOT_ASSET_SQLITE, privSqlite);
        } catch (Throwable t) {
            runOnUiThread(() -> { appendLogLine("内置组件释放失败：读取 assets 出错 " + t); });

            return false;
        }

        // 3) 找 busybox 候选（先看已可用的，否则逐个测）
        String busyboxSrc = usableBusybox;
        if (busyboxSrc == null) {
            for (String cand : BUSYBOX_CANDIDATES) {
                if (runRootOk(new String[]{"su", "-c", "'" + cand + "' nsenter --help >/dev/null 2>&1"})) {
                    busyboxSrc = cand;
                    break;
                }
            }
        }
        if (busyboxSrc == null && new File("/data/adb/magisk/busybox").canExecute()) { busyboxSrc = "/data/adb/magisk/busybox"; } // fallback: only link source, visible under su -c

        // 4) 拼 su -c 脚本，一次性落盘 + chmod + busybox 链接 + 清日志 + 写标记
        StringBuilder cmd = new StringBuilder();
        cmd.append("cp '").append(privScript.getAbsolutePath()).append("' '").append(BOOT_SCRIPT).append("'; ");
        cmd.append("chmod 755 '").append(BOOT_SCRIPT).append("'; ");
        cmd.append("cp '").append(privSqlite.getAbsolutePath()).append("' '").append(BOOT_SQLITE).append("'; ");
        cmd.append("chmod 755 '").append(BOOT_SQLITE).append("'; ");
        if (busyboxSrc != null && !BOOT_BUSYBOX.equals(busyboxSrc)) {
            cmd.append("mkdir -p /data/adb/ksu/bin; ");
            cmd.append("ln -sf '").append(busyboxSrc).append("' '").append(BOOT_BUSYBOX).append("'; ");
        }
        cmd.append("rm -f '").append(SYNC_LOG).append("'; ");
        cmd.append("printf 'v2.1\\n' > '").append(BOOT_MARKER).append("'");

        String out = runRootCapture(cmd.toString());
        boolean cpOk = sizeOfFile(BOOT_SCRIPT) > 0 && sizeOfFile(BOOT_SQLITE) > 0;
        boolean bbOk = findUsableBusybox() != null;
        if (!cpOk || !bbOk) {
            runOnUiThread(() -> { appendLogLine("内置组件释放失败：cp/busybox 未就位 out=" + (out == null ? "" : out)); });

            return false;
        }
        runOnUiThread(() -> { appendLogLine("内置组件已自动释放：eta_sync.sh=" + sizeOfFile(BOOT_SCRIPT)
                + "B sqlite3=" + sizeOfFile(BOOT_SQLITE) + "B busybox=" + (bbOk ? "ok" : "miss")); });

        return true;
    }

    private long sizeOfFile(String path) {
        try {
            File f = new File(path);
            return f.exists() && f.isFile() ? f.length() : 0L;
        } catch (Throwable t) {
            return 0L;
        }
    }

    /** 找到第一个能跑 `nsenter --help` 的可执行 busybox，返回其路径；没有返回 null。 */
    private String findUsableBusybox() {
        for (String cand : BUSYBOX_CANDIDATES) {
            if (runRootOk(new String[]{"su", "-c", "'" + cand + "' nsenter --help >/dev/null 2>&1"})) return cand;
        }
        return null;
    }

    /** 以 root 执行命令数组，返回是否 exit=0。 */
    private boolean runRootOk(String[] argv) {
        Process p = null;
        try {
            p = Runtime.getRuntime().exec(argv);
            try (OutputStream os = p.getOutputStream()) { os.close(); }
            try (InputStream is = p.getInputStream()) { drainSilently(is); }
            try (InputStream es = p.getErrorStream()) { drainSilently(es); }
            int rc = p.waitFor();
            return rc == 0;
        } catch (Throwable t) {
            return false;
        } finally {
            if (p != null) { try { p.destroy(); } catch (Throwable ignored) {} }
        }
    }

    /** 以 su -c 执行一条脚本字符串，返回合并输出前 ~200 字节。 */
    private String runRootCapture(String cmd) {
        Process p = null;
        try {
            p = Runtime.getRuntime().exec(new String[]{"su", "-c", cmd});
            try (OutputStream os = p.getOutputStream()) { os.close(); }
            StringBuilder sb = new StringBuilder();
            p.getInputStream().close();
            p.getErrorStream().close();
            int rc = p.waitFor();
            return rc == 0 ? "" : ("exit=" + rc);
        } catch (Throwable t) {
            return "ex:" + t;
        } finally {
            if (p != null) { try { p.destroy(); } catch (Throwable ignored) {} }
        }
    }

    /** 简单静默 drain：读空对流，避免子进程写满管道阻塞。 */
    private static void drainSilently(InputStream is) {
        try {
            byte[] buf = new byte[256];
            while (is.read(buf) != -1) { /* discard */ }
        } catch (Throwable ignored) {}
    }

    private void copyAssetToFile(String assetName, File dst) throws Exception {
        try (InputStream in = getAssets().open(assetName);
             FileOutputStream out = new FileOutputStream(dst)) {
            byte[] buf = new byte[8192];
            int n;
            while ((n = in.read(buf)) != -1) out.write(buf, 0, n);
            out.flush();
        }
    }

    /** 往日志框追加一行（结果区是 Mono 文本，resultView 可能尚未就绪，需在 UI 线程调用）。 */
    private void appendLogLine(String line) {
        if (resultView == null) return;
        CharSequence cur = resultView.getText();
        String text = cur == null ? "" : cur.toString();
        if (text.trim().isEmpty() || text.startsWith("勾选选项后点击下方按钮开始同步。")
                || text.startsWith("上次同步日志\n（暂无历史日志）")) {
            resultView.setText(line + "\n");
        } else {
            if (!text.endsWith("\n")) resultView.append("\n");
            resultView.append(line + "\n");
        }
        scrollResultToBottom();
    }

    private void showAboutDialog() {
        String version = "2.0";
        try {
            String vn = getPackageManager().getPackageInfo(getPackageName(), 0).versionName;
            if (!TextUtils.isEmpty(vn)) version = vn;
        } catch (Exception ignored) {
        }

        LinearLayout content = new LinearLayout(this);
        content.setOrientation(LinearLayout.VERTICAL);
        content.setPadding(dp(20), dp(16), dp(20), dp(8));

        TextView appName = new TextView(this);
        appName.setText("Eta 同步 v" + version);
        appName.setTextSize(17f);
        appName.setTypeface(Typeface.DEFAULT_BOLD);
        appName.setTextColor(Color.parseColor(C_PRIMARY_DARK));
        content.addView(appName, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        TextView desc = new TextView(this);
        desc.setText("本地备份与同步工具 · 基于 Eta 本体数据结构");
        desc.setTextSize(12f);
        desc.setLineSpacing(dp(1), 1.15f);
        desc.setTextColor(Color.parseColor(C_SUB));
        desc.setPadding(0, dp(4), 0, dp(4));
        content.addView(desc, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        content.addView(aboutTitle("致谢原作者"));
        TextView thanks = new TextView(this);
        thanks.setText("感谢 Eta 原作者 蛮吉（Mangi-11）开源 Eta");
        thanks.setTextSize(13f);
        thanks.setLineSpacing(dp(1), 1.15f);
        thanks.setTextColor(Color.parseColor(C_TEXT));
        content.addView(thanks, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        content.addView(aboutLink("GitHub：https://github.com/Mangi-11/Eta",
                "https://github.com/Mangi-11/Eta"));

        content.addView(aboutTitle("我的酷安"));
        content.addView(aboutLink("酷安：https://www.coolapk.com/u/3960658（ID 3960658）",
                "https://www.coolapk.com/u/3960658"));

        content.addView(aboutTitle("源码仓库"));
        TextView repoNote = new TextView(this);
        repoNote.setText(TextUtils.isEmpty(REPO_URL)
                ? "后续将在 GitHub 开源本工具源码（项目地址待定）"
                : "本工具源码已开源，欢迎 Star 与反馈");
        repoNote.setTextSize(13f);
        repoNote.setLineSpacing(dp(1), 1.15f);
        repoNote.setTextColor(Color.parseColor(C_TEXT));
        repoNote.setPadding(0, dp(4), 0, dp(4));
        content.addView(repoNote, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        if (!TextUtils.isEmpty(REPO_URL)) {
            content.addView(aboutLink("GitHub：" + REPO_URL, REPO_URL));
        } else {
            TextView repoPlaceholder = new TextView(this);
            repoPlaceholder.setText("GitHub：（创建后补充）");
            repoPlaceholder.setTextSize(13f);
            repoPlaceholder.setTextColor(Color.parseColor(C_MUTED));
            repoPlaceholder.setPadding(0, dp(4), 0, dp(4));
            content.addView(repoPlaceholder, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        }

        new AlertDialog.Builder(this)
                .setTitle("关于 Eta 同步")
                .setView(content)
                .setPositiveButton("关闭", null)
                .show();
    }

    private TextView aboutTitle(String text) {
        TextView t = new TextView(this);
        t.setText(text);
        t.setTextSize(14f);
        t.setTypeface(Typeface.DEFAULT_BOLD);
        t.setTextColor(Color.parseColor(C_PRIMARY));
        t.setPadding(0, dp(12), 0, dp(2));
        return t;
    }

    private TextView aboutLink(String text, final String url) {
        TextView t = new TextView(this);
        SpannableString ss = new SpannableString(text);
        ss.setSpan(new UnderlineSpan(), 0, ss.length(), 0);
        t.setText(ss);
        t.setTextSize(13f);
        t.setTextColor(Color.parseColor(C_PRIMARY));
        t.setGravity(Gravity.CENTER_VERTICAL);
        t.setMinHeight(dp(40));
        t.setPadding(0, dp(6), 0, dp(6));
        t.setOnClickListener(new View.OnClickListener() {
            @Override
            public void onClick(View v) {
                try {
                    startActivity(new Intent(Intent.ACTION_VIEW, Uri.parse(url)));
                } catch (Exception e) {
                    Toast.makeText(MainActivity.this, "无法打开链接：" + url, Toast.LENGTH_SHORT).show();
                }
            }
        });
        return t;
    }

    private Button smallButton(String text) {
        Button b = new Button(this);
        b.setText(text);
        b.setTextSize(12f);
        b.setTypeface(Typeface.DEFAULT_BOLD);
        b.setAllCaps(false);
        b.setTextColor(secondaryButtonColors());
        b.setBackgroundDrawable(secondaryButtonDrawable());
        b.setPadding(dp(14), dp(6), dp(14), dp(6));
        b.setMinWidth(0);
        b.setMinHeight(0);
        b.setStateListAnimator(null);
        return b;
    }

    private int dp(int value) {
        return (int) (value * getResources().getDisplayMetrics().density + 0.5f);
    }

    private GradientDrawable roundDrawable(String color, int radius, int strokeWidth, String strokeColor) {
        GradientDrawable d = new GradientDrawable();
        d.setShape(GradientDrawable.RECTANGLE);
        d.setColor(Color.parseColor(color));
        d.setCornerRadius(radius);
        if (strokeWidth > 0 && strokeColor != null) {
            d.setStroke(strokeWidth, Color.parseColor(strokeColor));
        }
        return d;
    }

    private StateListDrawable primaryButtonDrawable() {
        StateListDrawable sld = new StateListDrawable();
        sld.addState(new int[]{android.R.attr.state_enabled, android.R.attr.state_pressed},
                roundDrawable(C_PRIMARY_DARK, dp(14), 0, null));
        sld.addState(new int[]{-android.R.attr.state_enabled},
                roundDrawable("#B0BEC0", dp(14), 0, null));
        sld.addState(new int[]{android.R.attr.state_enabled},
                roundDrawable(C_PRIMARY, dp(14), 0, null));
        return sld;
    }

    private StateListDrawable secondaryButtonDrawable() {
        StateListDrawable sld = new StateListDrawable();
        sld.addState(new int[]{android.R.attr.state_enabled, android.R.attr.state_pressed},
                roundDrawable("#D4EBD6", dp(10), dp(1), C_PRIMARY_BORDER));
        sld.addState(new int[]{-android.R.attr.state_enabled},
                roundDrawable("#F2F4F6", dp(10), dp(1), "#DDE2E7"));
        sld.addState(new int[]{android.R.attr.state_enabled},
                roundDrawable(C_PRIMARY_SOFT, dp(10), dp(1), C_PRIMARY_BORDER));
        return sld;
    }

    private ColorStateList secondaryButtonColors() {
        return new ColorStateList(
                new int[][]{
                        new int[]{android.R.attr.state_enabled},
                        new int[]{-android.R.attr.state_enabled}
                },
                new int[]{
                        Color.parseColor(C_PRIMARY),
                        Color.parseColor("#9AA5AE")
                });
    }

    private ColorStateList optionBoxColors() {
        return new ColorStateList(
                new int[][]{
                        new int[]{android.R.attr.state_checked},
                        new int[]{-android.R.attr.state_checked}
                },
                new int[]{
                        Color.parseColor(C_PRIMARY),
                        Color.parseColor(C_MUTED)
                });
    }

    private LinearLayout.LayoutParams cardParams() {
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        lp.bottomMargin = dp(8);
        return lp;
    }

    private LinearLayout card() {
        LinearLayout box = new LinearLayout(this);
        box.setOrientation(LinearLayout.VERTICAL);
        box.setBackgroundDrawable(roundDrawable(C_CARD, dp(18), dp(1), C_DIVIDER));
        box.setPadding(dp(16), dp(14), dp(16), dp(14));
        box.setElevation(dp(2));
        return box;
    }

    private View withDivider(View child) {
        LinearLayout wrap = new LinearLayout(this);
        wrap.setOrientation(LinearLayout.VERTICAL);
        wrap.addView(child, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        View line = new View(this);
        line.setBackgroundColor(Color.parseColor(C_DIVIDER));
        LinearLayout.LayoutParams lineParams = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(1));
        lineParams.leftMargin = dp(2);
        lineParams.rightMargin = dp(2);
        wrap.addView(line, lineParams);
        return wrap;
    }

    private TextView sectionLabel(String text, String subtitle) {
        TextView label = new TextView(this);
        label.setText(text);
        label.setTextSize(16f);
        label.setTypeface(Typeface.DEFAULT_BOLD);
        label.setTextColor(Color.parseColor(C_PRIMARY_DARK));
        label.setLetterSpacing(0.02f);
        label.setPadding(0, 0, 0, dp(2));
        if (!TextUtils.isEmpty(subtitle)) {
            android.text.SpannableStringBuilder sb = new android.text.SpannableStringBuilder();
            sb.append(text).append('\n');
            int start = sb.length();
            sb.append(subtitle);
            sb.setSpan(new android.text.style.AbsoluteSizeSpan(dp(11), false),
                    start, sb.length(), android.text.Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
            sb.setSpan(new android.text.style.ForegroundColorSpan(Color.parseColor(C_MUTED)),
                    start, sb.length(), android.text.Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
            sb.setSpan(new android.text.style.StyleSpan(Typeface.NORMAL),
                    start, sb.length(), android.text.Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
            label.setText(sb);
        }
        label.setPadding(0, 0, 0, dp(10));
        return label;
    }

    private CheckBox optionBox(String label, boolean checked) {
        CheckBox box = new CheckBox(this);
        box.setText(label);
        box.setTextSize(14f);
        box.setTextColor(Color.parseColor(C_TEXT));
        box.setChecked(checked);
        box.setPadding(0, dp(4), dp(4), dp(4));
        box.setGravity(Gravity.CENTER_VERTICAL);
        box.setButtonTintList(optionBoxColors());
        return box;
    }

    private void updateChatCount() {
        if (chatCountView == null) return;
        int n = selectedChatIds.size();
        if (chatSourceResolved && !chatHasData) {
            chatCountView.setText("当前源无对话");
        } else if (n > 0) {
            chatCountView.setText("已选择 " + n + " 条对话");
        } else {
            chatCountView.setText("未选择对话");
        }
    }

    /** 按当前源是否真的有对话数据，决定对话复选框的可用性。 */
    private void applyChatAvailability(boolean hasData) {
        chatHasData = hasData;
        if (chatOption == null) return;
        boolean avail = hasData && !syncing;
        chatDisabled = !hasData;
        chatOption.setEnabled(avail);
        chatOption.setAlpha(hasData ? 1f : 0.45f);
        if (chatOption.isChecked() != avail) {
            chatOption.setChecked(avail);
        }
        if (viewChatButton != null) viewChatButton.setVisibility(avail ? View.VISIBLE : View.GONE);
        if (!hasData && chatCountView != null && chatSourceResolved) {
            chatCountView.setText("当前源无对话");
        }
    }

    /** 用当前源 allRows 的 id 集合裁剪 selectedChatIds，并同步 prefs 与计数。 */
    private void retainSelectedForCurrentRows() {
        Set<String> valid = new HashSet<>();
        for (String[] row : allRows) valid.add(row[0]);
        if (valid.isEmpty()) {
            selectedChatIds.clear();
        } else {
            selectedChatIds.retainAll(valid);
        }
        chatValidIds = valid;
        chatSourceResolved = true;
        saveOptions();
        updateChatCount();
    }

    private void showChatPicker() {
        if (chatDisabled || (chatSourceResolved && !chatHasData)) {
            if (resultView != null) resultView.setText("当前源无对话数据");
            return;
        }
        activeSelected = new HashSet<>(selectedChatIds);

        LinearLayout content = new LinearLayout(this);
        content.setOrientation(LinearLayout.VERTICAL);
        content.setBackgroundColor(Color.parseColor(C_CARD));
        content.setPadding(dp(16), dp(14), dp(16), dp(12));

        LinearLayout searchRow = new LinearLayout(this);
        searchRow.setOrientation(LinearLayout.HORIZONTAL);
        searchRow.setGravity(Gravity.CENTER_VERTICAL);
        searchRow.setPadding(0, 0, 0, dp(8));

        searchView = new EditText(this);
        searchView.setHint("搜索标题");
        searchView.setTextSize(13f);
        searchView.setTextColor(Color.parseColor(C_TEXT));
        searchView.setHintTextColor(Color.parseColor(C_MUTED));
        searchView.setSingleLine(true);
        searchView.setBackgroundDrawable(roundDrawable("#F5F6F8", dp(12), dp(1), "#DDE2E7"));
        searchView.setPadding(dp(12), dp(9), dp(12), dp(9));
        searchRow.addView(searchView, new LinearLayout.LayoutParams(0,
                ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        refreshButton = smallButton("刷新列表");
        searchRow.addView(refreshButton, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        content.addView(searchRow);

        LinearLayout actionRow = new LinearLayout(this);
        actionRow.setOrientation(LinearLayout.HORIZONTAL);
        actionRow.setGravity(Gravity.CENTER_VERTICAL);
        actionRow.setPadding(0, 0, 0, dp(6));
        selectAllButton = smallButton("全选");
        clearAllButton = smallButton("清空");
        LinearLayout.LayoutParams clearParams = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        clearParams.leftMargin = dp(8);
        actionRow.addView(selectAllButton);
        actionRow.addView(clearAllButton, clearParams);
        content.addView(actionRow);

        chatListStatus = new TextView(this);
        chatListStatus.setText("正在读取会话列表…");
        chatListStatus.setTextSize(12f);
        chatListStatus.setTextColor(Color.parseColor(C_MUTED));
        chatListStatus.setPadding(0, dp(2), 0, dp(4));
        content.addView(chatListStatus);

        chatList = new LinearLayout(this);
        chatList.setOrientation(LinearLayout.VERTICAL);
        chatList.setBackgroundDrawable(roundDrawable(C_INSET, dp(12), dp(1), C_INSET_BORDER));
        chatList.setPadding(dp(10), dp(4), dp(10), dp(4));
        ScrollView chatScroll = new ScrollView(this);
        chatScroll.addView(chatList, new ScrollView.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        chatScroll.setLayoutParams(new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(320)));
        content.addView(chatScroll);

        searchView.addTextChangedListener(new TextWatcher() {
            @Override public void beforeTextChanged(CharSequence s, int start, int count, int after) {}
            @Override public void onTextChanged(CharSequence s, int start, int before, int count) {
                renderChats(allRows);
            }
            @Override public void afterTextChanged(Editable s) {}
        });
        selectAllButton.setOnClickListener(v -> {
            if (chatDisabled) return;
            setVisibleChatsChecked(true);
        });
        clearAllButton.setOnClickListener(v -> setVisibleChatsChecked(false));
        refreshButton.setOnClickListener(v -> loadConversations());

        AlertDialog dialog = new AlertDialog.Builder(this)
                .setTitle("选择要同步的会话")
                .setView(content)
                .setPositiveButton("确定", (d, i) -> {
                    Set<String> valid = new HashSet<>();
                    for (String[] row : allRows) valid.add(row[0]);
                    selectedChatIds.clear();
                    for (String id : activeSelected) {
                        if (valid.contains(id)) selectedChatIds.add(id);
                    }
                    activeSelected = selectedChatIds;
                    saveOptions();
                    updateChatCount();
                    loadSourceSizes();
                })
                .setNegativeButton("取消", null)
                .setOnDismissListener(d -> activeSelected = selectedChatIds)
                .create();
        dialog.show();
        if (dialog.getWindow() != null) {
            dialog.getWindow().setLayout(
                    ViewGroup.LayoutParams.MATCH_PARENT, dp(680));
        }
        if (allRows.isEmpty()) {
            loadConversations();
        } else {
            renderChats(allRows);
        }
    }

    private void saveOptions() {
        if (prefs == null) return;
        SharedPreferences.Editor ed = prefs.edit();
        ed.putBoolean(KEY_CHAT, chatOption.isChecked());
        ed.putBoolean(KEY_SKILLS, skillsMemoryOption.isChecked());
        ed.putBoolean(KEY_TERMINAL, terminalOption.isChecked());
        ed.putBoolean(KEY_MODELS, modelsOption.isChecked());
        ed.putStringSet(KEY_CHAT_IDS, new HashSet<String>(selectedChatIds));
        List<String> pkgs = new ArrayList<>();
        for (CheckBox cb : pkgBoxes) {
            if (cb.isChecked() && cb.getTag() instanceof String) {
                pkgs.add((String) cb.getTag());
            }
        }
        if (!pkgBoxes.isEmpty()) {
            ed.putString(KEY_PKG_TARGETS, TextUtils.join(",", pkgs));
        }
        ed.apply();
    }

    private void setSyncControlsEnabled(boolean enabled) {
        syncing = !enabled;
        syncButton.setEnabled(enabled);
        refreshPkgButton.setEnabled(enabled);
        if (srcSelectButton != null) srcSelectButton.setEnabled(enabled);
        for (CheckBox cb : pkgBoxes) cb.setEnabled(enabled);
        chatOption.setEnabled(enabled && !chatDisabled);
        if (viewChatButton != null) viewChatButton.setEnabled(enabled);
        skillsMemoryOption.setEnabled(enabled);
        terminalOption.setEnabled(enabled);
        modelsOption.setEnabled(enabled);
        if (selectAllButton != null) selectAllButton.setEnabled(enabled);
        if (clearAllButton != null) clearAllButton.setEnabled(enabled);
        if (refreshButton != null) refreshButton.setEnabled(enabled);
        if (searchView != null) searchView.setEnabled(enabled);
        if (exportBackupButton != null) exportBackupButton.setEnabled(enabled);
        if (importBackupButton != null) importBackupButton.setEnabled(enabled);
    }

    private void setVisibleChatsChecked(boolean checked) {
        for (CheckBox cb : chatBoxes) {
            cb.setChecked(checked);
        }
    }

    private String formatTime(String raw) {
        try {
            long ms = Long.parseLong(raw.trim());
            return new SimpleDateFormat("MM-dd HH:mm", Locale.CHINA).format(new Date(ms));
        } catch (Exception ignored) {
            return raw;
        }
    }

    private void scrollResultToBottom() {
        final ScrollView scroll = resultScroll;
        if (scroll != null) {
            scroll.post(() -> scroll.fullScroll(View.FOCUS_DOWN));
        }
    }

    private void loadLastLog() {
        File log = new File(SYNC_LOG);
        if (!log.exists() || !log.canRead()) {
            resultView.setText("上次同步日志\n（暂无历史日志）");
            return;
        }
        try (BufferedReader reader = new BufferedReader(
                new InputStreamReader(new FileInputStream(log), "UTF-8"))) {
            List<String> lines = new ArrayList<>();
            String line;
            while ((line = reader.readLine()) != null) lines.add(line);
            int from = Math.max(0, lines.size() - 40);
            StringBuilder sb = new StringBuilder("上次同步日志\n");
            for (int i = from; i < lines.size(); i++) {
                sb.append(lines.get(i)).append('\n');
            }
            resultView.setText(sb.toString());
            scrollResultToBottom();
        } catch (Exception e) {
            resultView.setText("上次同步日志\n（读取失败: " + e + "）");
        }
    }

    private String formatDbSize(String bytesRaw) {
        try {
            long bytes = Long.parseLong(bytesRaw.trim());
            if (bytes >= 1024L * 1024 * 1024) {
                return String.format(Locale.CHINA, "%.1fG", bytes / (1024.0 * 1024 * 1024));
            }
            if (bytes >= 1024L * 1024) {
                return (bytes / (1024L * 1024)) + "M";
            }
            if (bytes >= 1024L) {
                return (bytes / 1024L) + "K";
            }
            return bytes + "B";
        } catch (Exception ignored) {
            return bytesRaw;
        }
    }

    private void renderPackages(final List<String[]> rows) {
        pkgBoxes.clear();
        pkgList.removeAllViews();
        for (String[] row : rows) {
            String pkg = row[0];
            String uid = row[1];
            String cat = row[2];
            String ver = row[3];
            String uv = row[4];
            String dbSize = row[5];
            boolean checked = hasPkgPref ? selectedPkgs.contains(pkg) : true;
            CheckBox cb = new CheckBox(this);
            String label = NATIVE_PKG.equals(pkg) ? pkg + " · 原版" : pkg;
            cb.setText(label + " · uid " + uid + " · cat " + cat + " · " + ver
                    + " · uv " + uv + " · " + formatDbSize(dbSize));
            cb.setTextSize(11f);
            cb.setTextColor(Color.parseColor(C_TEXT));
            cb.setSingleLine(false);
            cb.setMaxLines(Integer.MAX_VALUE);
            cb.setEllipsize(null);
            cb.setPadding(dp(2), dp(6), dp(4), dp(6));
            cb.setLineSpacing(dp(1), 1.12f);
            cb.setButtonTintList(optionBoxColors());
            cb.setTag(pkg);
            cb.setChecked(checked);
            cb.setEnabled(!syncing);
            cb.setOnCheckedChangeListener((button, c) -> {
                if (c) selectedPkgs.add(pkg);
                else selectedPkgs.remove(pkg);
                hasPkgPref = true;
                saveOptions();
            });
            pkgList.addView(withDivider(cb), new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
            pkgBoxes.add(cb);
        }
        if (rows.isEmpty()) {
            pkgListStatus.setText("未识别到改版包");
        } else {
            pkgListStatus.setText("识别到 " + rows.size() + " 个包");
        }
        pkgListStatus.setTextColor(Color.parseColor(C_MUTED));
        boolean srcValid = NATIVE_PKG.equals(srcPkg) || !TextUtils.isEmpty(srcBackupFile);
        if (!srcValid) {
            for (String[] row : rows) {
                if (srcPkg.equals(row[0])) {
                    srcValid = true;
                    break;
                }
            }
        }
        if (!srcValid) {
            String prevSrc = srcPkg;
            srcPkg = NATIVE_PKG;
            prefs.edit().putString(KEY_SRC_PKG, srcPkg).apply();
            if (!srcPkg.equals(prevSrc)) {
                allRows.clear();
                loadConversations();
            }
        }
        if (!srcPkg.equals(sizeLoadedPkg)) loadSourceSizes();
        updateSrcStatus();
    }

    private String srcLabel(String pkg) {
        if (NATIVE_PKG.equals(pkg)) return pkg + "（原版）";
        for (String[] row : pkgRows) {
            if (pkg.equals(row[0])) return pkg + "（改版）";
        }
        return pkg;
    }

    private void updateSrcStatus() {
        String text;
        if (!TextUtils.isEmpty(srcBackupFile)) {
            text = "原始备份（源）：备份 " + backupTimeTag(srcBackupFile)
                    + " (" + srcPkg + ") · "
                    + (bkSourceReady.equals(srcBackupFile) ? "备份源已就绪" : "备份源准备中…");
        } else {
            text = "原始备份（源）：" + srcLabel(srcPkg);
        }
        lastSrcStatusText = text;
        if (srcStatusView != null) srcStatusView.setText(text);
    }

    /** 从路径 eta_sync_20261230_222756.tar.gz / 目录名提取 "2026-12-30 22:27:56" 形式时间。 */
    private String backupTimeTag(String path) {
        String base = path == null ? "" : path;
        int slash = base.lastIndexOf('/');
        if (slash >= 0) base = base.substring(slash + 1);
        java.util.regex.Matcher m = java.util.regex.Pattern
                .compile("(\\d{4})(\\d{2})(\\d{2})_(\\d{2})(\\d{2})(\\d{2})").matcher(base);
        if (m.find()) {
            return m.group(1) + "-" + m.group(2) + "-" + m.group(3) + " "
                    + m.group(4) + ":" + m.group(5) + ":" + m.group(6);
        }
        return base;
    }

    /** 备份路径排序用: 目录名末段(形如 eta_sync_20261230_222756)降序，取最新在前。 */
    private String backupSortKey(String path) {
        int slash = path == null ? -1 : path.lastIndexOf('/');
        return slash >= 0 ? path.substring(slash + 1) : (path == null ? "" : path);
    }

    /** 备份行里取首选包名（pkgs 列逗号切第一段，去空白/后缀）。 */
    private String backupFirstPkg(String pkgsCol) {
        if (pkgsCol == null) return "";
        String first = pkgsCol.split(",")[0].trim();
        if (!first.matches("[A-Za-z0-9_.-]+")) return "";
        return first;
    }

    private String backupDisplayLine(String[] b) {
        String created = b[1].replace(" +0800", "").trim();
        String pkgs = b[4] == null ? "" : b[4].trim();
        String size = formatDbSize(b[3]);
        return "备份 · " + created + " · " + size + " · " + pkgs;
    }

    private AlertDialog srcPickerDialog = null;
    private boolean srcPickerLoading = false;
    private final List<String[]> srcPickerBackups = new ArrayList<>();

    private void showSrcPicker() {
        if (syncing) return;
        final List<String[]> backups = new ArrayList<>();
        srcPickerBackups.clear();
        srcPickerLoading = true;
        showSrcPickerUi(backups);
        new Thread(() -> {
            try {
                Process p = Runtime.getRuntime().exec(
                        new String[]{"su", "-c", SYNC_SCRIPT + " backups"});
                try (OutputStream os = p.getOutputStream()) { os.close(); }
                StringBuilder out = new StringBuilder();
                StringBuilder err = new StringBuilder();
                Thread ot = drain(p.getInputStream(), out);
                Thread et = drain(p.getErrorStream(), err);
                ot.start(); et.start();
                p.waitFor();
                ot.join(5000); et.join(5000);
                for (String line : out.toString().split("\n")) {
                    String t = line.trim();
                    if (!t.contains("|") || !t.startsWith("/")) continue;
                    String[] f = t.split("\\|");
                    if (f.length < 6) continue;
                    String path = f[0].trim();
                    String created = f[1].trim();
                    String count = f[2].trim();
                    String bytes = f[3].trim();
                    String pkgs = f[4].trim();
                    String uv = f[5].trim();
                    if (!count.matches("[0-9]+") || !bytes.matches("[0-9]+")) continue;
                    backups.add(new String[]{path, created, count, bytes, pkgs, uv});
                }
            } catch (Exception ignored) {}
            Collections.sort(backups, (a, b) -> backupSortKey(b[0]).compareTo(backupSortKey(a[0])));
            runOnUiThread(() -> {
                srcPickerLoading = false;
                srcPickerBackups.clear();
                srcPickerBackups.addAll(backups);
                if (srcPickerDialog != null && srcPickerDialog.isShowing()) {
                    srcPickerDialog.dismiss();
                    showSrcPickerUi(new ArrayList<>(srcPickerBackups));
                }
            });
        }, "eta-src-backups").start();
    }

    private void showSrcPickerUi(final List<String[]> backups) {
        List<String> pkgs = new ArrayList<>();
        pkgs.add(NATIVE_PKG);
        for (String[] row : pkgRows) {
            if (!NATIVE_PKG.equals(row[0])) pkgs.add(row[0]);
        }
        final List<String> itemKeys = new ArrayList<>();
        final List<String> itemTexts = new ArrayList<>();
        int checked = -1;
        for (String pkg : pkgs) {
            itemKeys.add("pkg:" + pkg);
            itemTexts.add(srcLabel(pkg));
            if (TextUtils.isEmpty(srcBackupFile) && pkg.equals(srcPkg)) checked = itemTexts.size() - 1;
        }
        if (srcPickerLoading && backups.isEmpty()) {
            itemKeys.add("loading");
            itemTexts.add("正在读取备份列表…");
        } else if (backups.isEmpty()) {
            itemKeys.add("none");
            itemTexts.add("(暂无备份)");
        } else {
            for (String[] b : backups) {
                itemKeys.add("bk:" + b[0]);
                itemTexts.add(backupDisplayLine(b));
                if (!TextUtils.isEmpty(srcBackupFile) && srcBackupFile.equals(b[0])) {
                    checked = itemTexts.size() - 1;
                }
            }
        }
        final String[] items = itemTexts.toArray(new String[0]);
        final int checkedIdx = checked;
        AlertDialog dlg = new AlertDialog.Builder(this)
                .setTitle("原始备份（源）· 已导入备份见下")
                .setSingleChoiceItems(items, checkedIdx, (d, which) -> {
                    String key = itemKeys.get(which);
                    if (key.equals("none") || key.equals("loading")) { d.dismiss(); return; }
                    d.dismiss();
                    if (key.startsWith("pkg:")) {
                        String newSrc = key.substring(4);
                        boolean wasBackup = !TextUtils.isEmpty(srcBackupFile);
                        if (!newSrc.equals(srcPkg) || wasBackup) {
                            srcBackupFile = "";
                            bkPreparedPath = "";
                            bkSourceReady = "";
                            srcPkg = newSrc;
                            prefs.edit().putString(KEY_SRC_PKG, srcPkg)
                                    .remove(KEY_SRC_BACKUP).apply();
                            updateSrcStatus();
                            allRows.clear();
                            chatSourceResolved = false;
                            chatHasData = false;
                            chatDisabled = false;
                            chatValidIds = new HashSet<>();
                            loadConversations();
                            loadSourceSizes();
                        }
                    } else if (key.startsWith("bk:")) {
                        String path = key.substring(3);
                        String bkPkg = "";
                        for (String[] b : backups) {
                            if (path.equals(b[0])) { bkPkg = backupFirstPkg(b[4]); break; }
                        }
                        if (TextUtils.isEmpty(bkPkg)) bkPkg = NATIVE_PKG;
                        boolean changed = !path.equals(srcBackupFile) || !bkPkg.equals(srcPkg);
                        srcBackupFile = path;
                        bkPreparedPath = "";
                        bkSourceReady = "";
                        srcPkg = bkPkg;
                        prefs.edit().putString(KEY_SRC_PKG, srcPkg)
                                .putString(KEY_SRC_BACKUP, srcBackupFile).apply();
                        updateSrcStatus();
                        if (chatListStatus != null) {
                            chatListStatus.setText("备份源准备中…");
                            chatListStatus.setTextColor(Color.parseColor("#888888"));
                        }
                        if (chatCountView != null) chatCountView.setText("备份源准备中…");
                        allRows.clear();
                        chatSourceResolved = false;
                        chatHasData = false;
                        chatDisabled = false;
                        chatValidIds = new HashSet<>();
                        if (changed) {
                            loadConversations();
                            loadSourceSizes();
                        }
                    }
                })
                .setNegativeButton("取消", null)
                .show();
        srcPickerDialog = dlg;
    }

    private void loadPackages() {
        if (loadingPkgs) return;
        loadingPkgs = true;
        pkgListStatus.setText("正在识别改版包…");
        pkgListStatus.setTextColor(Color.parseColor("#888888"));
        new Thread(() -> {
            try {
                String cmd = SYNC_SCRIPT + " list 2>&1";
                Process p = Runtime.getRuntime().exec(new String[]{"su", "-c", cmd});
                try (OutputStream os = p.getOutputStream()) {
                    os.close();
                }
                StringBuilder out = new StringBuilder();
                StringBuilder err = new StringBuilder();
                Thread outThread = drain(p.getInputStream(), out);
                Thread errThread = drain(p.getErrorStream(), err);
                outThread.start();
                errThread.start();
                int rc = p.waitFor();
                outThread.join(5000);
                errThread.join(5000);
                if (rc != 0) {
                    String detail = (err.toString().trim() + " " + out.toString().trim()).trim();
                    if (TextUtils.isEmpty(detail)) detail = "no output";
                    final String message = "识别改版包失败(exit=" + rc + "): " + detail;
                    runOnUiThread(() -> {
                        pkgListStatus.setText(message);
                        pkgListStatus.setTextColor(Color.parseColor("#C62828"));
                    });
                } else {
                    final List<String[]> rows = new ArrayList<>();
                    for (String line : out.toString().split("\n")) {
                        String s = line.trim();
                        if (!s.contains("|") || !s.contains("uid=") || !s.contains("cat=")) continue;
                        String[] parts = s.split("\\|");
                        if (parts.length < 6) continue;
                        String pkg = parts[0].trim();
                        if (!pkg.matches("[A-Za-z0-9_.-]+")) continue;
                        String uid = "", cat = "", dbSize = "", ver = "", uv = "";
                        for (String part : parts) {
                            String f = part.trim();
                            if (f.startsWith("uid=")) uid = f.substring(4);
                            else if (f.startsWith("cat=")) cat = f.substring(4);
                            else if (f.startsWith("eta.db=")) dbSize = f.substring(7);
                            else if (f.startsWith("ver=")) ver = f.substring(4);
                            else if (f.startsWith("user_version=")) uv = f.substring(13);
                        }
                        rows.add(new String[]{pkg, uid, cat, ver, uv, dbSize});
                    }
                    rows.add(0, new String[]{NATIVE_PKG, "10658", "146", "4.0.4-rc4", "38", NATIVE_DB_SIZE});
                    runOnUiThread(() -> {
                        pkgRows.clear();
                        pkgRows.addAll(rows);
                        renderPackages(pkgRows);
                    });
                }
            } catch (Exception e) {
                final String message = "识别改版包异常: " + e.toString();
                runOnUiThread(() -> {
                    pkgListStatus.setText(message);
                    pkgListStatus.setTextColor(Color.parseColor("#C62828"));
                });
            } finally {
                loadingPkgs = false;
            }
        }, "eta-pkg-load").start();
    }

    private void showChatLoadError(String message) {
        allRows.clear();
        chatBoxes.clear();
        chatValidIds = new HashSet<>();
        chatSourceResolved = true;
        applyChatAvailability(false);
        if (chatList != null) chatList.removeAllViews();
        if (chatListStatus != null) {
            chatListStatus.setText(message);
            chatListStatus.setTextColor(Color.parseColor("#C62828"));
        }
        resultView.setText(message);
    }

    private void renderChats(final List<String[]> rows) {
        if (chatList == null || chatListStatus == null || searchView == null) return;
        chatBoxes.clear();
        chatList.removeAllViews();
        String query = searchView.getText().toString().trim().toLowerCase(Locale.CHINA);
        int shown = 0;
        for (String[] row : rows) {
            String id = row[0];
            String title = row[1].replace('\r', ' ').replace('\n', ' ');
            if (!query.isEmpty() && !title.toLowerCase(Locale.CHINA).contains(query)) continue;
            if (title.length() > 64) title = title.substring(0, 64) + "…";
            CheckBox cb = new CheckBox(this);
            cb.setText(title + "  (" + formatTime(row[2]) + ")");
            cb.setTextSize(12f);
            cb.setTextColor(Color.parseColor(C_TEXT));
            cb.setPadding(dp(2), dp(4), dp(4), dp(4));
            cb.setButtonTintList(optionBoxColors());
            cb.setTag(id);
            cb.setChecked(activeSelected.contains(id));
            cb.setOnCheckedChangeListener((button, checked) -> {
                if (checked) activeSelected.add(id);
                else activeSelected.remove(id);
                saveOptions();
            });
            chatList.addView(withDivider(cb), new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
            chatBoxes.add(cb);
            shown++;
        }
        if (allRows.isEmpty()) {
            chatListStatus.setText("未读到会话记录");
        } else if (query.isEmpty()) {
            chatListStatus.setText("共 " + shown + " 条会话（按更新时间倒序）");
        } else {
            chatListStatus.setText("匹配 " + shown + " / " + allRows.size() + " 条会话");
        }
        chatListStatus.setTextColor(Color.parseColor(C_MUTED));
    }

    /** 备份源: 确保 /data/local/tmp/eta_sync_bk_src 已解包 (由 SYNC_SCRIPT srcfile=<path> list 触发)。
     *  同步执行, 必须在后台线程调用; 成功返回 true。 */
    /** 备份源就绪判定：BK_SRC_DB 存在且量级与备份库相符（>100MB）。 */
    private static boolean bkDbReady() {
        try {
            File f = new File(BK_SRC_DB);
            return f.exists() && f.length() > 100L * 1024L * 1024L;
        } catch (Exception e) {
            return false;
        }
    }

    private boolean ensureBackupSource(final String bkPath) {
        if (TextUtils.isEmpty(bkPath)) return false;
        if (bkPreparedPath.equals(bkPath) && bkDbReady()) {
            bkSourceReady = bkPath;
            return true;
        }
        bkPrepareBusy = true;
        boolean sawSrcLine = false;
        try {
            String cmd = SYNC_SCRIPT + " srcfile=" + bkPath + " list 2>&1";
            Process p = Runtime.getRuntime().exec(new String[]{"su", "-c", cmd});
            try (OutputStream os = p.getOutputStream()) { os.close(); }
            StringBuilder out = new StringBuilder();
            StringBuilder err = new StringBuilder();
            Thread ot = drain(p.getInputStream(), out);
            Thread et = drain(p.getErrorStream(), err);
            ot.start(); et.start();
            int rc = p.waitFor();
            ot.join(5000); et.join(5000);
            // 脚本侧 terminal_rootfs 符号链接告警可能使 rc!=0 回落原版主包；
            // 只要输出里出现 SRC_BACKUP| 行即视为解包准备成功
            if (out.toString().contains("SRC_BACKUP|")) sawSrcLine = true;
            if ((rc == 0 || sawSrcLine) && bkDbReady()) {
                bkPreparedPath = bkPath;
                bkSourceReady = bkPath;
                return true;
            }
            bkSourceReady = "";
            return false;
        } catch (Exception e) {
            bkSourceReady = "";
            return false;
        } finally {
            bkPrepareBusy = false;
        }
    }

    private String currentSourceDb(String pkg) {
        if (!TextUtils.isEmpty(srcBackupFile)) return BK_SRC_DB;
        return "/data/user/0/" + pkg + DB_SUFFIX;
    }

    private void loadConversations() {
        final String pkg = srcPkg;
        final String bkPath = srcBackupFile;
        if (pkg == null || !pkg.matches("[A-Za-z0-9_.-]+")) return;
        final boolean stale = loadingChats && (!pkg.equals(loadingChatsPkg)
                || !bkPath.equals(loadingChatsBk));
        if (stale) {
            loadingChats = false; // 源已切换，作废旧批次，允许立刻发起新请求
        } else if (loadingChats) {
            return;
        }
        final int gen = ++chatLoadGen;
        loadingChats = true;
        loadingChatsPkg = pkg;
        loadingChatsBk = bkPath;
        if (chatListStatus != null) {
            chatListStatus.setText(!TextUtils.isEmpty(bkPath) ? "备份源准备中…" : "正在读取会话列表…");
            chatListStatus.setTextColor(Color.parseColor("#888888"));
        }
        new Thread(() -> {
            String errorMsg = null;
            final List<String[]> rows = new ArrayList<>();
            try {
                if (!TextUtils.isEmpty(bkPath)) {
                    runOnUiThread(() -> {
                        if (chatListStatus != null && bkPath.equals(srcBackupFile))
                            chatListStatus.setText("备份源准备中…（解包约 27s）");
                        if (bkPath.equals(srcBackupFile)) updateSrcStatus();
                    });
                    if (!ensureBackupSource(bkPath)) {
                        runOnUiThread(() -> {
                            if (bkPath.equals(srcBackupFile)) updateSrcStatus();
                        });
                        throw new IllegalStateException("备份解包失败: " + bkPath);
                    }
                }
                String db = currentSourceDb(pkg);
                String cmd = NS + " " + SQLITE + " " + db + " \"" + SQL + "\"";
                Process p = Runtime.getRuntime().exec(new String[]{"su", "-c", cmd});
                try (OutputStream os = p.getOutputStream()) {
                    os.close();
                }
                StringBuilder out = new StringBuilder();
                StringBuilder err = new StringBuilder();
                Thread outThread = drain(p.getInputStream(), out);
                Thread errThread = drain(p.getErrorStream(), err);
                outThread.start();
                errThread.start();
                int rc = p.waitFor();
                outThread.join(5000);
                errThread.join(5000);
                if (rc != 0) {
                    String detail = (err.toString().trim() + " " + out.toString().trim()).trim();
                    if (TextUtils.isEmpty(detail)) detail = "no output";
                    errorMsg = "读取会话失败(exit=" + rc + "): " + detail;
                } else {
                    for (String line : out.toString().split("\n")) {
                        String s = line.trim();
                        if (s.isEmpty()) continue;
                        String[] parts = s.split("\\|", 3);
                        if (parts.length < 3) continue;
                        if (!parts[0].matches("[A-Za-z0-9_-]+")) continue;
                        rows.add(parts);
                    }
                }
            } catch (Exception e) {
                errorMsg = "读取会话异常: " + e.toString();
            }
            final String fErr = errorMsg;
            runOnUiThread(() -> {
                if (gen != chatLoadGen) return; // 过期批次
                loadingChats = false;
                loadingChatsPkg = "";
                loadingChatsBk = "";
                if (!pkg.equals(srcPkg) || !bkPath.equals(srcBackupFile)) {
                    // 源已再次切换，丢弃过期结果并为当前源重载
                    loadConversations();
                    return;
                }
                if (!TextUtils.isEmpty(bkPath)) updateSrcStatus();
                if (fErr != null) {
                    showChatLoadError(fErr);
                } else {
                    allRows.clear();
                    chatValidIds = new HashSet<>();
                    allRows.addAll(rows);
                    chatSourceResolved = true;
                    applyChatAvailability(!allRows.isEmpty());
                    renderChats(allRows);
                    retainSelectedForCurrentRows();
                    loadSourceSizes();
                }
            });
        }, "eta-chat-load").start();
    }

    private Thread drain(final java.io.InputStream is, final StringBuilder out) {
        return new Thread(() -> {
            try (BufferedReader reader = new BufferedReader(new InputStreamReader(is, "UTF-8"))) {
                String line;
                while ((line = reader.readLine()) != null) {
                    synchronized (out) {
                        out.append(line).append('\n');
                    }
                }
            } catch (Exception ignored) {
            }
        }, "eta-sync-drain");
    }

    private Thread drainLive(final java.io.InputStream is, final StringBuilder out) {
        return new Thread(() -> {
            final StringBuilder pending = new StringBuilder();
            int pendingLines = 0;
            long lastFlush = System.currentTimeMillis();
            try (BufferedReader reader = new BufferedReader(new InputStreamReader(is, "UTF-8"))) {
                String line;
                while ((line = reader.readLine()) != null) {
                    synchronized (out) {
                        out.append(line).append('\n');
                    }
                    pending.append(line).append('\n');
                    pendingLines++;
                    long now = System.currentTimeMillis();
                    if (pendingLines >= 20 || now - lastFlush >= 100) {
                        final String chunk = pending.toString();
                        pending.setLength(0);
                        pendingLines = 0;
                        lastFlush = now;
                        resultView.post(() -> appendResult(chunk));
                    }
                }
            } catch (Exception ignored) {
            }
            if (pending.length() > 0) {
                final String chunk = pending.toString();
                resultView.post(() -> appendResult(chunk));
            }
        }, "eta-sync-live-drain");
    }

    private void appendResult(String chunk) {
        resultView.append(chunk);
        scrollResultToBottom();
    }

    private void startSync() {
        if (syncing) return;
        List<String> args = new ArrayList<>();
        args.add("src=" + srcPkg);
        if (!TextUtils.isEmpty(srcBackupFile)) args.add("srcfile=" + srcBackupFile);
        if (skillsMemoryOption.isChecked()) {
            args.add("skills");
            args.add("memory");
        }
        if (terminalOption.isChecked()) args.add("terminal");
        if (modelsOption.isChecked()) args.add("models");
        if (chatOption.isChecked()) {
            Set<String> validIds = new HashSet<>();
            for (String[] row : allRows) validIds.add(row[0]);
            List<String> chatIds = new ArrayList<>();
            for (String id : selectedChatIds) {
                if (validIds.contains(id)) chatIds.add(id);
            }
            if (chatIds.isEmpty()) {
                resultView.setText("请选择要同步的会话");
                return;
            }
            args.add("chat=" + TextUtils.join(",", chatIds));
        }
        if (args.isEmpty()) {
            resultView.setText("请至少勾选一项要同步的内容");
            return;
        }
        List<String> pkgs = new ArrayList<>();
        for (CheckBox cb : pkgBoxes) {
            if (cb.isChecked() && cb.getTag() instanceof String) {
                pkgs.add((String) cb.getTag());
            }
        }
        if (pkgs.isEmpty()) {
            resultView.setText("请至少勾选一个包");
            return;
        }
        for (String pkg : pkgs) args.add("pkg=" + pkg);

        StringBuilder cmd = new StringBuilder(SYNC_SCRIPT);
        for (String arg : args) cmd.append(' ').append(arg);
        final String command = cmd.toString();

        setSyncControlsEnabled(false);
        resultView.setText("同步中…\n" + command + "\n");
        scrollResultToBottom();
        new Thread(() -> {
            final StringBuilder out = new StringBuilder();
            try {
                Process p = Runtime.getRuntime().exec(new String[]{"su", "-c", command});
                try (OutputStream os = p.getOutputStream()) {
                    os.close();
                }
                // 并发读取 stdout 与 stderr，避免任一管道写满导致死锁；同时增量刷新 UI
                Thread outThread = drainLive(p.getInputStream(), out);
                Thread errThread = drainLive(p.getErrorStream(), out);
                outThread.start();
                errThread.start();
                int rc = p.waitFor();
                outThread.join(5000);
                errThread.join(5000);
                final String tail = rc == 0
                        ? "\n=== 已同步完成 ===\n[exit=0]\n"
                        : "\n=== 同步失败（exit=" + rc + "） ===\n[exit=" + rc + "]\n";
                synchronized (out) {
                    out.append(tail);
                }
                resultView.post(() -> appendResult(tail));
            } catch (Exception e) {
                final String errText = "执行异常: " + e.toString()
                        + "\n=== 同步失败（执行异常） ===\n";
                synchronized (out) {
                    out.append(errText);
                }
                resultView.post(() -> appendResult(errText));
            }
            runOnUiThread(() -> setSyncControlsEnabled(true));
        }, "eta-sync").start();
    }

    private List<String> checkedPackages() {
        List<String> pkgs = new ArrayList<>();
        for (CheckBox cb : pkgBoxes) {
            if (cb.isChecked() && cb.getTag() instanceof String) {
                pkgs.add((String) cb.getTag());
            }
        }
        return pkgs;
    }

    private List<String> checkedBackupParts() {
        List<String> parts = new ArrayList<>();
        if (chatOption.isChecked()) parts.add("chat");
        if (skillsMemoryOption.isChecked()) {
            parts.add("skills");
            parts.add("memory");
        }
        if (terminalOption.isChecked()) parts.add("terminal");
        if (modelsOption.isChecked()) parts.add("models");
        return parts;
    }

    private List<String> checkedBackupLabels() {
        List<String> labels = new ArrayList<>();
        if (chatOption.isChecked()) labels.add("对话");
        if (skillsMemoryOption.isChecked()) labels.add("技能与记忆");
        if (terminalOption.isChecked()) labels.add("工具终端");
        if (modelsOption.isChecked()) labels.add("模型");
        return labels;
    }

    private void resetSourceSizes() {
        sizeDbBytes = -1L;
        sizeChatBytes = -1L;
        sizeModelBytes = -1L;
        sizeSkillsTreeBytes = -1L;
        sizeMemoryTreeBytes = -1L;
        sizeMemoryExtraBytes = -1L;
        sizeRootfsBytes = -1L;
        sizeLoadedPkg = "";
    }

    /** 四项同步内容的动态标签：未测到时只显示基础名（绝不回退到 4.9G 字面量）。 */
    private void applySourceSizeLabels() {
        if (chatOption != null) {
            chatOption.setText(sizeChatBytes > 0
                    ? "对话 (约 " + formatDbSize(String.valueOf(sizeChatBytes)) + ")" : "对话");
        }
        if (modelsOption != null) {
            modelsOption.setText(sizeModelBytes > 0
                    ? "模型 (约 " + formatDbSize(String.valueOf(sizeModelBytes)) + ")" : "模型");
        }
        if (skillsMemoryOption != null) {
            long sm = sizeSkillsTreeBytes >= 0 || sizeMemoryTreeBytes >= 0 || sizeMemoryExtraBytes >= 0
                    ? Math.max(0L, sizeSkillsTreeBytes) + Math.max(0L, sizeMemoryTreeBytes)
                      + Math.max(0L, sizeMemoryExtraBytes) : -1L;
            skillsMemoryOption.setText(sm > 0
                    ? "技能与记忆 (约 " + formatDbSize(String.valueOf(sm)) + ")" : "技能与记忆");
        }
        if (terminalOption != null) {
            terminalOption.setText(sizeRootfsBytes > 0
                    ? "工具终端 (约 " + formatDbSize(String.valueOf(sizeRootfsBytes)) + " 慢)" : "工具终端");
        }
    }

    /** 只读测量当前源的四项体积：eta.db 字节 / skills+memory 树 / rootfs 树。 */
    private void loadSourceSizes() {
        final String pkg = srcPkg;
        final String bkPath = srcBackupFile;
        resetSourceSizes();
        applySourceSizeLabels();
        if (pkg == null || !pkg.matches("[a-z0-9._]+")) {
            sizeLoadedPkg = "";
            return;
        }
        final String rootPref = TextUtils.isEmpty(bkPath)
                ? "/data/user/0/" + pkg
                : BK_SRC_DIR;
        // 方案 B：脚本写到 /data/local/tmp（10739 可读），由根侧 su -c 解析可执行文件与
        // 命令串（App 侧不直接触碰 /data/adb/ksu），pkg 作为参数 $1 传入。
        final String script = "#!/system/bin/sh\n"
                + "PKG=\"$1\"\n"
                + "IDSC=\"$2\"\n"
                + "B=\"" + rootPref + "/files\"\n"
                + "D=$(stat -c %s \"" + rootPref + "/databases/eta.db\" 2>/dev/null || echo 0)\n"
                + "SK=$(du -sk $B/skills 2>/dev/null | awk '{print $1}')\n"
                + "ME=$(du -sk $B/memory 2>/dev/null | awk '{print $1}')\n"
                + "EX=$( (stat -c %s $B/eta_append.md $B/eta_purge.md $B/eta_triggers.txt $B/memory/eta_append.md $B/memory/eta_purge.md $B/memory/eta_triggers.txt 2>/dev/null || true) | awk '{s+=$1} END{print s+0}' )\n"
                + "RF=$(du -sk $B/terminal/debian/rootfs 2>/dev/null | awk '{print $1}')\n"
                + "DB=\"" + rootPref + "/databases/eta.db\"\n"
                + "SQ=/data/local/tmp/eta_migrate_sqlite3\n"
                + "IDSC=$(printf '%s' \"$IDSC\" | tr -cd 'A-Za-z0-9_,-')\n"
                + "IN=\"\"\n"
                + "W=\"\"\n"
                + "if [ -n \"$IDSC\" ]; then\n"
                + "  IN=$(printf '%s' \"$IDSC\" | tr ',' '\\n' | sed \"s/^/'/;s/$/'/\" | tr '\\n' ',' | sed 's/,$//')\n"
                + "  W=\" WHERE id IN ($IN)\"\n"
                + "fi\n"
                + "WC=\"\"\n"
                + "if [ -n \"$IDSC\" ]; then WC=\" WHERE conversation_id IN ($IN)\"; fi\n"
                + "WM=\"\"\n"
                + "if [ -n \"$IDSC\" ]; then WM=\" WHERE m.conversation_id IN ($IN)\"; fi\n"
                + "Q1=\"SELECT\n"
                + " COALESCE((SELECT SUM(\n"
                + "   LENGTH(COALESCE(id,''))+LENGTH(COALESCE(title,''))+LENGTH(COALESCE(history_json,''))+\n"
                + "   LENGTH(COALESCE(applied_runtime_run_ids_json,''))+LENGTH(COALESCE(roleplay_json,''))+\n"
                + "   LENGTH(COALESCE(revisions_json,''))+LENGTH(COALESCE(model_id,''))+LENGTH(COALESCE(project_id,''))\n"
                + " ) FROM conversations$W),0) +\n"
                + " COALESCE((SELECT SUM(\n"
                + "   LENGTH(COALESCE(content,''))+LENGTH(COALESCE(type,''))+LENGTH(COALESCE(tool_name,''))+\n"
                + "   LENGTH(COALESCE(arguments_summary,''))+LENGTH(COALESCE(result_summary,''))+\n"
                + "   LENGTH(COALESCE(images_json,''))+LENGTH(COALESCE(tools_json,''))+\n"
                + "   LENGTH(COALESCE(sources_json,''))+LENGTH(COALESCE(compaction_archive_id,''))+\n"
                + "   LENGTH(COALESCE(tool_status,''))\n"
                + " ) FROM conversation_messages$WC),0) +\n"
                + " COALESCE((SELECT SUM(LENGTH(COALESCE(c.content,''))+LENGTH(COALESCE(c.field,'')))\n"
                + "   FROM agent_text_chunks c JOIN conversation_messages m ON m.id=c.owner_id AND c.owner_table='conversation_messages'$WM),0) +\n"
                + " COALESCE((SELECT SUM(LENGTH(COALESCE(id,''))+LENGTH(COALESCE(name,''))+LENGTH(COALESCE(instructions,''))+\n"
                + "   LENGTH(COALESCE(working_dir_kind,''))+LENGTH(COALESCE(working_dir_path,''))) FROM projects),0);\"\n"
                + "Q2=\"SELECT\n"
                + " COALESCE((SELECT SUM(\n"
                + "   LENGTH(COALESCE(id,''))+LENGTH(COALESCE(type,''))+LENGTH(COALESCE(name,''))+\n"
                + "   LENGTH(COALESCE(base_url,''))+LENGTH(COALESCE(api_key,''))+LENGTH(COALESCE(system_prompt,''))+\n"
                + "   LENGTH(COALESCE(custom_headers_json,''))+LENGTH(COALESCE(custom_body_json,''))+\n"
                + "   LENGTH(COALESCE(endpoint_mode,''))+LENGTH(COALESCE(anthropic_version,''))+\n"
                + "   LENGTH(COALESCE(auth_mode,''))+LENGTH(COALESCE(vertex_project,''))+LENGTH(COALESCE(vertex_location,''))\n"
                + " ) FROM model_providers),0) +\n"
                + " COALESCE((SELECT SUM(\n"
                + "   LENGTH(COALESCE(id,''))+LENGTH(COALESCE(provider_id,''))+LENGTH(COALESCE(model_id,''))+\n"
                + "   LENGTH(COALESCE(display_name,''))+LENGTH(COALESCE(owned_by,''))+\n"
                + "   LENGTH(COALESCE(input_modalities_json,''))+LENGTH(COALESCE(output_modalities_json,''))+\n"
                + "   LENGTH(COALESCE(reasoning_capabilities_json,''))+LENGTH(COALESCE(reasoning_capabilities_override_json,''))+\n"
                + "   LENGTH(COALESCE(custom_headers_json,''))+LENGTH(COALESCE(custom_body_json,''))+LENGTH(COALESCE(source,''))+\n"
                + "   LENGTH(COALESCE(api_protocol_override,''))+LENGTH(COALESCE(base_url_override,''))+LENGTH(COALESCE(reasoning_field,''))\n"
                + " ) FROM provider_models),0);\"\n"
                + "CB=$(\"$SQ\" \"$DB\" \"$Q1\" 2>/tmp/szprobe_err || true)\n"
                + "MB=$(\"$SQ\" \"$DB\" \"$Q2\" 2>>/tmp/szprobe_err || true)\n"
                + "X1=$(stat -c %s \"" + rootPref + "/shared_prefs/eta_model_picker_prefs.xml\" 2>/dev/null)\n"
                + "X2=$(stat -c %s \"" + rootPref + "/shared_prefs/eta_enhancement_ui_history.xml\" 2>/dev/null)\n"
                + "MB_TOTAL=$(awk -v a=\"${MB:-0}\" -v b=\"${X1:-0}\" -v c=\"${X2:-0}\" 'BEGIN{print a+b+c}')\n"
                + "CB=${CB:-0}; MB_TOTAL=${MB_TOTAL:-0}\n"
                + "case \"$CB\" in ''|*[!0-9]*) CB=0;; esac\n"
                + "case \"$MB_TOTAL\" in ''|*[!0-9]*) MB_TOTAL=0;; esac\n"
                + "echo \"SIZES|${D:-0}|${SK:-0}|${ME:-0}|${EX:-0}|${RF:-0}|${CB}|${MB_TOTAL}\"\n";
        if (!TextUtils.isEmpty(bkPath)) {
            // 占位防重复并发；失败时清空
            sizeLoadedPkg = "bk:" + bkPath;
        }
        final String ids = TextUtils.join(",", new ArrayList<>(selectedChatIds)).replaceAll("[^A-Za-z0-9_,-]", "");
        final String cmd = NS + " sh " + SIZE_SCRIPT + " " + pkg + " " + ids;
        // 写进 App 自己的私有 files（/data/local/tmp 为 shell:shell 0755，10739 无写权限）
        try {
            java.io.File f = new java.io.File(SIZE_SCRIPT);
            java.io.File dir = f.getParentFile();
            if (dir != null && !dir.exists()) dir.mkdirs();
            java.io.FileOutputStream fos = new java.io.FileOutputStream(f);
            try {
                fos.write(script.getBytes("UTF-8"));
                fos.flush();
            } finally {
                fos.close();
            }
            f.setReadable(true, false);
        } catch (Exception e) {
            sizeLoadedPkg = "";
            return;
        }
        new Thread(() -> {
            long db = -1, cb = -1, mb = -1, sk = -1, me = -1, ex = -1, rf = -1;
            String raw = "";
            try {
                if (!TextUtils.isEmpty(bkPath) && !ensureBackupSource(bkPath)) {
                    runOnUiThread(() -> {
                        if (bkPath.equals(srcBackupFile)) updateSrcStatus();
                    });
                    throw new IllegalStateException("备份解包失败: " + bkPath);
                }
                Process p = Runtime.getRuntime().exec(new String[]{"su", "-c", cmd});
                try (OutputStream os = p.getOutputStream()) { os.close(); }
                StringBuilder out = new StringBuilder();
                StringBuilder err = new StringBuilder();
                Thread ot = drain(p.getInputStream(), out);
                Thread et = drain(p.getErrorStream(), err);
                ot.start(); et.start();
                p.waitFor();
                ot.join(5000); et.join(5000);
                raw = out.toString();
                for (String line : raw.split("\n")) {
                    String t = line.trim();
                    if (!t.startsWith("SIZES|")) continue;
                    String[] f = t.split("\\|");
                    if (f.length < 8) continue;
                    try {
                        db = Long.parseLong(f[1].trim());
                        sk = Long.parseLong(f[2].trim()) * 1024L;
                        me = Long.parseLong(f[3].trim()) * 1024L;
                        ex = Long.parseLong(f[4].trim());
                        rf = Long.parseLong(f[5].trim()) * 1024L;
                        cb = Long.parseLong(f[6].trim());
                        mb = Long.parseLong(f[7].trim());
                    } catch (Exception ignored) {}
                }
            } catch (Exception e) {
                raw = "ERR " + e;
            }
            final long fdb = db, fcb = cb, fmb = mb, fsk = sk, fme = me, fex = ex, frf = rf;
            final String fraw = raw;
            runOnUiThread(() -> {
                if (!pkg.equals(srcPkg) || !bkPath.equals(srcBackupFile)) return; // 源已再次切换，丢弃旧结果
                if (fdb > 0 || fcb > 0 || fmb > 0 || fsk > 0 || fme > 0 || frf > 0) {
                    sizeDbBytes = fdb > 0 ? fdb : -1L;
                    sizeChatBytes = fcb > 0 ? fcb : -1L;
                    sizeModelBytes = fmb > 0 ? fmb : -1L;
                    sizeSkillsTreeBytes = fsk > 0 ? fsk : -1L;
                    sizeMemoryTreeBytes = fme > 0 ? fme : -1L;
                    sizeMemoryExtraBytes = fex > 0 ? fex : -1L;
                    sizeRootfsBytes = frf > 0 ? frf : -1L;
                } else {
                    sizeLoadedPkg = "";
                }
                if (!TextUtils.isEmpty(bkPath)) updateSrcStatus();
                applySourceSizeLabels();
            });
        }, "eta-src-sizes").start();
    }

    private String srcDbSize() {
        if (!TextUtils.isEmpty(srcBackupFile)) {
            if (sizeDbBytes > 0) return String.valueOf(sizeDbBytes);
            try {
                Process p = Runtime.getRuntime().exec(new String[]{"su", "-c",
                        "stat -c %s " + BK_SRC_DB + " 2>/dev/null"});
                java.io.BufferedReader br = new java.io.BufferedReader(
                        new InputStreamReader(p.getInputStream(), "UTF-8"));
                String line = br.readLine();
                br.close();
                p.waitFor();
                if (line != null && line.trim().matches("[0-9]+")) return line.trim();
            } catch (Exception ignored) {}
            return "0";
        }
        if (NATIVE_PKG.equals(srcPkg)) return NATIVE_DB_SIZE;
        for (String[] row : pkgRows) {
            if (srcPkg.equals(row[0])) return row[5];
        }
        return "";
    }

    private String estimateBackupSize(List<String> parts) {
        long total = 0;
        boolean known = false;
        boolean loaded = sizeDbBytes > 0 || sizeRootfsBytes > 0
                || sizeSkillsTreeBytes > 0 || sizeMemoryTreeBytes > 0;
        boolean needDb = parts.contains("chat") || parts.contains("models");
        if (needDb) {
            long db = sizeDbBytes > 0 ? sizeDbBytes : -1L;
            if (db <= 0) {
                try { db = Long.parseLong(srcDbSize().trim()); } catch (Exception ignored) {}
            }
            if (db > 0) { total += db; known = true; }
        }
        if (parts.contains("skills") && sizeSkillsTreeBytes > 0) {
            total += sizeSkillsTreeBytes; known = true;
        }
        if (parts.contains("memory")) {
            long m = Math.max(0L, sizeMemoryTreeBytes) + Math.max(0L, sizeMemoryExtraBytes);
            if (m > 0) { total += m; known = true; }
        }
        if (parts.contains("terminal") && sizeRootfsBytes > 0) {
            total += sizeRootfsBytes; known = true;
        }
        if (!TextUtils.isEmpty(srcBackupFile) && !loaded) {
            // 备份源: 直接按解包目录估算四项，避免显示主包 591M 误导
            long db = 0;
            try {
                db = new File(BK_SRC_DB).length();
            } catch (Exception ignored) {}
            if (needDb && db > 0) { total += db; known = true; }
        }
        String tail = loaded ? "" : "（部分体积未就绪）";
        return (known ? "预计大小约 " + formatDbSize(String.valueOf(total)) + tail + " · " : "")
                + "输出到 " + BACKUP_DIR;
    }

    private void runScript(final String command, final String header,
                           final String okText, final String failText) {
        runScript(command, header, okText, failText, null, null);
    }

    private void runScript(final String command, final String header,
                           final String okText, final String failText,
                           final String statusOk, final String statusFail) {
        if (syncing) return;
        setSyncControlsEnabled(false);
        if (backupStatusView != null && statusOk != null) {
            backupStatusView.setText("执行中… " + header);
            backupStatusView.setTextColor(Color.parseColor("#888888"));
        }
        resultView.setText(header + "\n" + command + "\n");
        scrollResultToBottom();
        new Thread(() -> {
            final StringBuilder out = new StringBuilder();
            boolean ok = false;
            try {
                Process p = Runtime.getRuntime().exec(new String[]{"su", "-c", command});
                try (OutputStream os = p.getOutputStream()) {
                    os.close();
                }
                Thread outThread = drainLive(p.getInputStream(), out);
                Thread errThread = drainLive(p.getErrorStream(), out);
                outThread.start();
                errThread.start();
                int rc = p.waitFor();
                outThread.join(5000);
                errThread.join(5000);
                ok = (rc == 0);
                final String tail = ok
                        ? "\n" + okText + "\n[exit=0]\n"
                        : "\n" + failText + "（exit=" + rc + "）\n[exit=" + rc + "]\n";
                synchronized (out) {
                    out.append(tail);
                }
                resultView.post(() -> appendResult(tail));
            } catch (Exception e) {
                final String errText = "执行异常: " + e.toString()
                        + "\n" + failText + "（执行异常）\n";
                synchronized (out) {
                    out.append(errText);
                }
                resultView.post(() -> appendResult(errText));
            }
            final boolean finalOk = ok;
            runOnUiThread(() -> {
                if (backupStatusView != null && statusOk != null) {
                    backupStatusView.setText(finalOk ? statusOk : statusFail);
                    backupStatusView.setTextColor(
                            Color.parseColor(finalOk ? "#2E7D32" : "#C62828"));
                }
                setSyncControlsEnabled(true);
            });
        }, "eta-script-run").start();
    }

    private void showExportBackupDialog() {
        if (syncing) return;
        final List<String> parts = checkedBackupParts();
        final List<String> labels = checkedBackupLabels();
        if (parts.isEmpty()) {
            resultView.setText("请至少勾选一项同步内容");
            return;
        }
        LinearLayout content = new LinearLayout(this);
        content.setOrientation(LinearLayout.VERTICAL);
        content.setBackgroundColor(Color.parseColor(C_CARD));
        content.setPadding(dp(16), dp(14), dp(16), dp(12));

        LinearLayout summaryPanel = new LinearLayout(this);
        summaryPanel.setOrientation(LinearLayout.VERTICAL);
        summaryPanel.setBackgroundDrawable(roundDrawable(C_PRIMARY_SOFT, dp(12), dp(1), C_PRIMARY_BORDER));
        summaryPanel.setPadding(dp(12), dp(10), dp(12), dp(10));
        TextView summary = new TextView(this);
        summary.setText("将备份：" + TextUtils.join("、", labels));
        summary.setTextSize(15f);
        summary.setTypeface(Typeface.DEFAULT_BOLD);
        summary.setTextColor(Color.parseColor(C_PRIMARY_DARK));
        summaryPanel.addView(summary);
        content.addView(summaryPanel);

        TextView srcLine = new TextView(this);
        srcLine.setText(!TextUtils.isEmpty(srcBackupFile)
                ? "源包：" + srcPkg + "（备份 " + backupTimeTag(srcBackupFile) + "）"
                : "源包：" + srcPkg + (NATIVE_PKG.equals(srcPkg) ? "（原版）" : "（改版）"));
        srcLine.setTextSize(12f);
        srcLine.setTextColor(Color.parseColor(C_SUB));
        srcLine.setPadding(0, dp(6), 0, 0);
        content.addView(srcLine);

        TextView sizeView = new TextView(this);
        sizeView.setText(estimateBackupSize(parts));
        sizeView.setTextSize(12f);
        sizeView.setTextColor(Color.parseColor(C_MUTED));
        sizeView.setPadding(0, dp(4), 0, 0);
        content.addView(sizeView);

        new AlertDialog.Builder(this)
                .setTitle("导出备份")
                .setView(content)
                .setNegativeButton("取消", null)
                .setPositiveButton("开始导出", (d, i) -> {
                    String ts = new SimpleDateFormat("yyyyMMdd_HHmmss", Locale.CHINA)
                            .format(new Date());
                    String out = BACKUP_DIR + "/eta_sync_" + ts;
                    String statusOk = "已导出备份压缩包（" + srcPkg + "）→ " + out + ".tar.gz"
                            + "（含：" + TextUtils.join("、", labels) + "）";
                    runScript(SYNC_SCRIPT + " backup out=" + out
                                    + " parts=" + TextUtils.join(",", parts)
                                    + " pkg=" + srcPkg,
                            "备份中…",
                            "===== 备份完成 =====", "===== 备份失败 =====",
                            statusOk, "导出失败，详见日志");
                })
                .show();
    }

    private void showImportBackupDialog() {
        if (syncing) return;
        backupStatusView.setText("正在读取备份列表…");
        backupStatusView.setTextColor(Color.parseColor("#888888"));
        new Thread(() -> {
            final List<String[]> backups = new ArrayList<>();
            final String[] error = new String[]{null};
            try {
                Process p = Runtime.getRuntime().exec(
                        new String[]{"su", "-c", SYNC_SCRIPT + " backups"});
                try (OutputStream os = p.getOutputStream()) {
                    os.close();
                }
                StringBuilder out = new StringBuilder();
                StringBuilder err = new StringBuilder();
                Thread outThread = drain(p.getInputStream(), out);
                Thread errThread = drain(p.getErrorStream(), err);
                outThread.start();
                errThread.start();
                int rc = p.waitFor();
                outThread.join(5000);
                errThread.join(5000);
                if (rc != 0) {
                    String detail = (err.toString().trim() + " " + out.toString().trim()).trim();
                    error[0] = "读取备份列表失败(exit=" + rc + "): "
                            + (TextUtils.isEmpty(detail) ? "no output" : detail);
                } else {
                    for (String line : out.toString().split("\n")) {
                        String s = line.trim();
                        if (!s.contains("|") || !s.startsWith("/")) continue;
                        String[] parts = s.split("\\|");
                        if (parts.length < 6) continue;
                        String path = parts[0].trim();
                        String created = parts[1].trim();
                        String count = parts[2].trim();
                        String bytes = parts[3].trim();
                        String pkgs = parts[4].trim();
                        String uv = parts[5].trim();
                        if (!count.matches("[0-9]+") || !bytes.matches("[0-9]+")) continue;
                        backups.add(new String[]{path, created, count, bytes, pkgs, uv});
                    }
                }
            } catch (Exception e) {
                error[0] = "读取备份列表异常: " + e.toString();
            }
            runOnUiThread(() -> showImportBackupPicker(backups, error[0]));
        }, "eta-backups-load").start();
    }

    private void showImportBackupPicker(final List<String[]> backups, final String error) {
        if (error != null) {
            backupStatusView.setText(error);
            backupStatusView.setTextColor(Color.parseColor("#C62828"));
        } else if (backups.isEmpty()) {
            backupStatusView.setText("没有找到备份");
            backupStatusView.setTextColor(Color.parseColor("#888888"));
        } else {
            backupStatusView.setText("找到 " + backups.size() + " 个备份");
            backupStatusView.setTextColor(Color.parseColor("#2E7D32"));
        }
        LinearLayout content = new LinearLayout(this);
        content.setOrientation(LinearLayout.VERTICAL);
        content.setBackgroundColor(Color.parseColor(C_CARD));
        content.setPadding(dp(16), dp(14), dp(16), dp(12));

        final RadioGroup group = new RadioGroup(this);
        group.setBackgroundDrawable(roundDrawable(C_INSET, dp(12), dp(1), C_INSET_BORDER));
        group.setPadding(dp(10), dp(6), dp(10), dp(6));
        if (error != null || backups.isEmpty()) {
            TextView empty = new TextView(this);
            empty.setText(error != null ? error : "没有找到备份");
            empty.setTextSize(13f);
            empty.setTextColor(Color.parseColor(error != null ? C_DANGER : C_MUTED));
            empty.setPadding(dp(8), dp(10), dp(8), dp(10));
            content.addView(empty);
        } else {
            for (int i = 0; i < backups.size(); i++) {
                String[] b = backups.get(i);
                RadioButton rb = new RadioButton(this);
                rb.setId(i + 1);
                String created = b[1].replace(" +0800", "");
                String uv = b[5].startsWith("uv=") ? b[5] : "uv=" + b[5];
                rb.setText(created + " · " + b[2] + " 个包 · " + formatDbSize(b[3])
                        + " · " + b[4] + " · " + uv);
                rb.setTextSize(12f);
                rb.setTextColor(Color.parseColor(C_TEXT));
                rb.setPadding(dp(2), dp(6), dp(4), dp(6));
                rb.setLineSpacing(dp(1), 1.12f);
                rb.setButtonTintList(optionBoxColors());
                group.addView(rb);
            }
            ScrollView scroll = new ScrollView(this);
            scroll.addView(group, new ScrollView.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
            scroll.setLayoutParams(new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, dp(320)));
            content.addView(scroll);
        }

        AlertDialog dialog = new AlertDialog.Builder(this)
                .setTitle("导入备份")
                .setView(content)
                .setNegativeButton("取消", null)
                .setPositiveButton("确定", (d, i) -> {
                    if (error != null || backups.isEmpty()) return;
                    int checkedId = group.getCheckedRadioButtonId();
                    if (checkedId <= 0 || checkedId > backups.size()) {
                        resultView.setText("请选择要导入的备份");
                        return;
                    }
                    confirmRestore(backups.get(checkedId - 1));
                })
                .create();
        dialog.show();
        if (dialog.getWindow() != null) {
            dialog.getWindow().setLayout(
                    ViewGroup.LayoutParams.MATCH_PARENT, dp(520));
        }
    }

    private void confirmRestore(final String[] backup) {
        String ts = new SimpleDateFormat("yyyyMMdd_HHmmss", Locale.CHINA).format(new Date());
        String message = "确认导入：将用该备份覆盖 " + backup[4]
                + " 的数据库，当前数据会先自动备份到 /data/local/tmp/eta_sync_preimport_"
                + ts + "/。继续？";
        new AlertDialog.Builder(this)
                .setTitle("确认导入")
                .setMessage(message)
                .setNegativeButton("取消", null)
                .setPositiveButton("继续", (d, i) -> runScript(
                        SYNC_SCRIPT + " restore file=" + backup[0],
                        "导入中…",
                        "===== 导入完成 =====",
                        "===== 导入失败 =====",
                        "导入完成，请重启对应改版 App 生效",
                        "导入失败，详见日志"))
                .show();
    }
}
