using System;
using System.Collections.Generic;
using System.IO;
using System.Linq;
using UnityEditor;
using UnityEditor.Build;
using UnityEditor.Build.Reporting;
using UnityEngine;

namespace AdsorixSDK.EditorTools
{
    /// <summary>What was found, and what to do about it.</summary>
    internal sealed class SetupFinding
    {
        public bool Ok;
        public string Title;
        public string WhatToDo; // empty when Ok

        public SetupFinding(bool ok, string title, string whatToDo)
        {
            Ok = ok;
            Title = title;
            WhatToDo = ok ? string.Empty : whatToDo;
        }
    }

    /// <summary>
    /// Looks at the project for the things the Adsorix SDK needs on Android and iOS and says what to do about each. It only reads and never
    /// changes a setting: they belong to the game. Open it from the menu "Adsorix > Check setup"; the same list is printed as warnings
    /// when a player build starts.
    /// </summary>
    internal static class SetupChecks
    {
        private const string PackageName = "com.adsorix.sdk";

        public static List<SetupFinding> Run(BuildTarget target)
        {
            var findings = new List<SetupFinding>();
            string root = PackageRoot();
            if (target == BuildTarget.Android) CheckAndroid(findings, root);
            else if (target == BuildTarget.iOS) CheckIos(findings, root);
            else findings.Add(new SetupFinding(true, "The build target " + target + " needs nothing from the SDK (rewarded ads run on Android and iOS; "
                + "elsewhere the SDK answers NOT_AVAILABLE, and in the editor it uses a stub).", string.Empty));
            return findings;
        }

        private static void CheckAndroid(List<SetupFinding> findings, string root)
        {
            bool aar = root != null && File.Exists(Path.Combine(root, "Runtime", "Plugins", "Android", "adsorix-sdk.aar"));
            findings.Add(new SetupFinding(aar, "adsorix-sdk.aar is in Runtime/Plugins/Android",
                "Build the Android library and copy it there: see Runtime/Plugins/Android/README.txt in the package."));

            findings.Add(new SetupFinding(
                // Auto (0) lets Unity pick its own minimum, which is 22 or higher in Unity 2021.3.
                (int)PlayerSettings.Android.minSdkVersion == 0 || (int)PlayerSettings.Android.minSdkVersion >= 21,
                "Minimum API level is 21 or higher",
                "Project Settings > Player > Other Settings > Minimum API Level: choose API level 21 or higher."));

            findings.Add(new SetupFinding(
                HasKotlinStdlib(),
                "The Kotlin standard library is added to the Gradle build",
                "Install the External Dependency Manager (it reads the package's AdsorixDependencies.xml), or switch on Player > Publishing Settings > "
                + "Custom Main Gradle Template and add  implementation 'org.jetbrains.kotlin:kotlin-stdlib:1.9.24'  to its dependencies."));

            findings.Add(new SetupFinding(
                PlayerSettings.Android.forceInternetPermission || aar,
                "The INTERNET permission reaches the app",
                "The .aar brings it with its own manifest. Without the .aar, set Internet Access to Require in Player > Other Settings."));
        }

        private static void CheckIos(List<SetupFinding> findings, string root)
        {
            string swift = root == null ? null : Path.Combine(root, "Runtime", "Plugins", "iOS", "AdsorixSDK");
            bool copied = swift != null && Directory.Exists(swift) && Directory.GetFiles(swift, "*.swift").Length > 0;
            findings.Add(new SetupFinding(copied, "The Swift SDK sources are in Runtime/Plugins/iOS/AdsorixSDK",
                "From the root of the repository run  node tools/sync-native.mjs  and then  node unity/Tools~/generate-meta.mjs  "
                + "(Unity ignores files without a .meta file in a package)."));

            bool metas = !copied || Directory.GetFiles(swift, "*.swift").All(f => File.Exists(f + ".meta"));
            findings.Add(new SetupFinding(metas, "Every Swift file has its .meta file",
                "Run  node unity/Tools~/generate-meta.mjs  and commit the .meta files."));

            findings.Add(new SetupFinding(
                IosVersionAtLeast(13, 0),
                "Target minimum iOS version is 13.0 or higher",
                "Project Settings > Player > Other Settings > Target minimum iOS Version: 13.0 or higher."));
        }

        private static bool HasKotlinStdlib()
        {
            // The External Dependency Manager, when present, resolves AdsorixDependencies.xml by itself.
            if (AppDomain.CurrentDomain.GetAssemblies().Any(a => a.GetName().Name.StartsWith("Google.JarResolver", StringComparison.Ordinal))) return true;
            string[] templates =
            {
                Path.Combine("Assets", "Plugins", "Android", "mainTemplate.gradle"),
                Path.Combine("Assets", "Plugins", "Android", "baseProjectTemplate.gradle"),
                Path.Combine("Assets", "Plugins", "Android", "launcherTemplate.gradle"),
            };
            return templates.Any(t => File.Exists(t) && File.ReadAllText(t).Contains("kotlin-stdlib"));
        }

        private static bool IosVersionAtLeast(int major, int minor)
        {
            Version found;
            string text = PlayerSettings.iOS.targetOSVersionString ?? string.Empty;
            if (text.IndexOf('.') < 0) text += ".0";
            if (!Version.TryParse(text, out found)) return false;
            return found >= new Version(major, minor);
        }

        private static string PackageRoot()
        {
            var info = UnityEditor.PackageManager.PackageInfo.FindForAssembly(typeof(SetupChecks).Assembly);
            if (info != null && !string.IsNullOrEmpty(info.resolvedPath)) return info.resolvedPath;
            // Embedded in Assets (for example while developing the package): look for the package folder by its name.
            string guid = AssetDatabase.FindAssets("Adsorix.Runtime t:AssemblyDefinitionAsset").FirstOrDefault();
            if (guid == null) return null;
            string asmdef = AssetDatabase.GUIDToAssetPath(guid);
            return Path.GetFullPath(Path.Combine(Path.GetDirectoryName(asmdef) ?? string.Empty, ".."));
        }
    }

    /// <summary>The window of "Adsorix > Check setup".</summary>
    internal sealed class AdsorixSetupWindow : EditorWindow
    {
        private Vector2 scroll;
        private List<SetupFinding> findings = new List<SetupFinding>();
        private BuildTarget target;

        [MenuItem("Adsorix/Check setup")]
        private static void Open()
        {
            GetWindow<AdsorixSetupWindow>("Adsorix setup").Refresh();
        }

        private void OnEnable()
        {
            Refresh();
        }

        private void Refresh()
        {
            target = EditorUserBuildSettings.activeBuildTarget;
            findings = SetupChecks.Run(target);
            Repaint();
        }

        private void OnGUI()
        {
            EditorGUILayout.LabelField("Adsorix SDK " + Adsorix.Version + ", build target: " + target, EditorStyles.boldLabel);
            if (GUILayout.Button("Check again", GUILayout.Width(120))) Refresh();
            EditorGUILayout.Space();

            scroll = EditorGUILayout.BeginScrollView(scroll);
            foreach (SetupFinding finding in findings)
            {
                if (finding.Ok)
                {
                    EditorGUILayout.HelpBox(finding.Title, MessageType.Info);
                }
                else
                {
                    EditorGUILayout.HelpBox(finding.Title + "\n\nWhat to do: " + finding.WhatToDo, MessageType.Warning);
                }
            }
            EditorGUILayout.EndScrollView();

            EditorGUILayout.Space();
            EditorGUILayout.HelpBox(
                "In the editor the SDK uses a stub: it answers a made-up reward after a short delay and says so in the console. "
                + "The real player only runs in an Android or iOS build.",
                MessageType.None);
        }
    }

    /// <summary>Prints the same findings as warnings when a build starts. It never stops the build.</summary>
    internal sealed class AdsorixBuildCheck : IPreprocessBuildWithReport
    {
        public int callbackOrder
        {
            get { return 0; }
        }

        public void OnPreprocessBuild(BuildReport report)
        {
            foreach (SetupFinding finding in SetupChecks.Run(report.summary.platform))
            {
                if (!finding.Ok) Debug.LogWarning("[Adsorix] " + finding.Title + " - not so. " + finding.WhatToDo);
            }
        }
    }
}
