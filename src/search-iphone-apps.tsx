import {
  Action,
  ActionPanel,
  Icon,
  Keyboard,
  List,
  LocalStorage,
  Toast,
  closeMainWindow,
  open,
  showHUD,
  showToast,
} from "@raycast/api";
import { usePromise } from "@raycast/utils";
import { execFile } from "node:child_process";
import { useEffect, useMemo, useState } from "react";
import { promisify } from "node:util";
import { checkAccessibilityTrusted, launchIPhoneApp, listIPhoneApps } from "./lib/helper";
import { IPhoneAppInfo } from "./types";

const execFileAsync = promisify(execFile);
const RECENT_STORAGE_KEY = "recent_iphone_bundle_ids";
const MAX_RECENT = 15;

export default function Command() {
  const { data: apps, isLoading, error, revalidate } = usePromise(listIPhoneApps);
  const [recentIds, setRecentIds] = useState<string[]>([]);
  const metadataAccessDenied = apps?.some((app) => app.metadataAccessDenied) ?? false;

  useEffect(() => {
    LocalStorage.getItem<string>(RECENT_STORAGE_KEY).then((raw) => {
      if (!raw) return;
      try {
        const parsed = JSON.parse(raw);
        if (Array.isArray(parsed)) {
          setRecentIds(parsed.filter((item): item is string => typeof item === "string"));
        }
      } catch {
        // Ignore malformed storage
      }
    });
  }, []);

  async function recordRecent(bundleId: string) {
    const updated = [bundleId, ...recentIds.filter((id) => id !== bundleId)].slice(0, MAX_RECENT);
    setRecentIds(updated);
    await LocalStorage.setItem(RECENT_STORAGE_KEY, JSON.stringify(updated));
  }

  async function handleLaunch(app: IPhoneAppInfo, queryOverride?: string) {
    const trusted = await checkAccessibilityTrusted();
    if (!trusted) {
      await showToast({
        style: Toast.Style.Failure,
        title: "Accessibility Permission Required",
        message: "Enable Accessibility for Raycast so it can drive Spotlight.",
        primaryAction: {
          title: "Open Accessibility Settings",
          onAction: () => {
            open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility");
          },
        },
      });
      return;
    }

    await recordRecent(app.bundleId);
    await closeMainWindow({ clearRootSearch: true });

    const targetApp = queryOverride ? { ...app, name: queryOverride } : app;
    const result = await launchIPhoneApp(targetApp);
    if (!result.ok) {
      await showHUD(result.message);
    }
  }

  async function handleOpenMirroring() {
    await closeMainWindow({ clearRootSearch: true });
    await execFileAsync("open", ["-a", "iPhone Mirroring"]);
  }

  const { recentApps, otherApps } = useMemo(() => {
    const list = apps ?? [];
    if (recentIds.length === 0) {
      return { recentApps: [] as IPhoneAppInfo[], otherApps: list };
    }
    const recentOrder = new Map(recentIds.map((id, idx) => [id, idx]));
    const recent: IPhoneAppInfo[] = [];
    const others: IPhoneAppInfo[] = [];
    for (const app of list) {
      if (recentOrder.has(app.bundleId)) {
        recent.push(app);
      } else {
        others.push(app);
      }
    }
    recent.sort((a, b) => (recentOrder.get(a.bundleId) ?? 0) - (recentOrder.get(b.bundleId) ?? 0));
    return { recentApps: recent, otherApps: others };
  }, [apps, recentIds]);

  useEffect(() => {
    if (error) {
      showToast({
        style: Toast.Style.Failure,
        title: "Failed to load iPhone apps",
        message: error.message,
      });
    }
  }, [error]);

  useEffect(() => {
    if (!metadataAccessDenied) return;
    showToast({
      style: Toast.Style.Failure,
      title: "Some iPhone App Names Are Unavailable",
      message: "macOS denied Raycast access to app metadata. The list uses the names available to Launch Services.",
      primaryAction: {
        title: "Open Privacy & Security",
        onAction: () => {
          open("x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension");
        },
      },
    });
  }, [metadataAccessDenied]);

  function renderAppItem(app: IPhoneAppInfo) {
    const altName = app.searchNames.find((n) => n !== app.name);
    const icon = app.iconPath ? { source: app.iconPath } : { fileIcon: app.path };
    const keywords = Array.from(new Set([...app.searchNames, app.bundleId, ...app.bundleId.split(".")]));

    return (
      <List.Item
        key={app.bundleId}
        icon={icon}
        title={app.name}
        subtitle={altName ? `${altName} · ${app.bundleId}` : app.bundleId}
        keywords={keywords}
        actions={
          <ActionPanel>
            <ActionPanel.Section>
              <Action title="Open in Spotlight" icon={Icon.Play} onAction={() => handleLaunch(app)} />
              {altName && (
                <Action
                  title="Launch with Alternate Name"
                  icon={Icon.Text}
                  onAction={() => handleLaunch(app, altName)}
                />
              )}
              <Action
                title="Open iPhone Mirroring"
                icon={Icon.Mobile}
                shortcut={{ modifiers: ["cmd"], key: "m" }}
                onAction={handleOpenMirroring}
              />
            </ActionPanel.Section>
            <ActionPanel.Section>
              <Action.CopyToClipboard
                title="Copy Bundle ID"
                content={app.bundleId}
                shortcut={{ modifiers: ["cmd"], key: "c" }}
              />
              <Action.ShowInFinder path={app.path} shortcut={{ modifiers: ["cmd", "shift"], key: "f" }} />
              <Action
                title="Refresh iPhone Apps"
                icon={Icon.ArrowClockwise}
                shortcut={Keyboard.Shortcut.Common.Refresh}
                onAction={() => revalidate()}
              />
            </ActionPanel.Section>
          </ActionPanel>
        }
      />
    );
  }

  return (
    <List
      isLoading={isLoading}
      searchBarPlaceholder="Search iPhone Mirroring apps (name, English/Chinese, bundle ID)..."
    >
      {recentApps.length > 0 && (
        <List.Section title="Recent" subtitle={String(recentApps.length)}>
          {recentApps.map(renderAppItem)}
        </List.Section>
      )}
      <List.Section
        title={recentApps.length > 0 ? "All iPhone Apps" : "iPhone Apps"}
        subtitle={String(otherApps.length)}
      >
        {otherApps.map(renderAppItem)}
      </List.Section>
      {!isLoading && (apps?.length ?? 0) === 0 && (
        <List.EmptyView
          icon={Icon.Mobile}
          title="No iPhone Mirroring Apps Found"
          description="Pair your iPhone with iPhone Mirroring first so macOS syncs its app placeholders."
          actions={
            <ActionPanel>
              <Action title="Open iPhone Mirroring" icon={Icon.Mobile} onAction={handleOpenMirroring} />
              <Action title="Refresh" icon={Icon.ArrowClockwise} onAction={() => revalidate()} />
            </ActionPanel>
          }
        />
      )}
    </List>
  );
}
