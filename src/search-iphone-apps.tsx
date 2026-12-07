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
import { t, chooseMirrorFolder, checkAccessibilityTrusted, launchIPhoneApp, listIPhoneApps } from "./lib/helper";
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
        title: t("Accessibility Permission Required"),
        message: t("Enable Accessibility for Raycast so it can drive Spotlight."),
        primaryAction: {
          title: t("Open Accessibility Settings"),
          onAction: () => {
            open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility");
          },
        },
      });
      return;
    }

    await recordRecent(app.bundleId);
    await closeMainWindow({ clearRootSearch: true });

    const result = await launchIPhoneApp(app, queryOverride);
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
        title: t("Failed to load iPhone apps"),
        message: error.message,
      });
    }
  }, [error]);

  useEffect(() => {
    if (!metadataAccessDenied) return;
    showToast({
      style: Toast.Style.Failure,
      title: t("Some iPhone App Names Are Unavailable"),
      message: t("Choose the mirror folder from the action menu to read localized names."),
    });
  }, [metadataAccessDenied]);

  function renderAppItem(app: IPhoneAppInfo) {
    const altName = app.searchNames.find((n) => n !== app.name);
    const icon = app.iconPath ? { source: app.iconPath } : { fileIcon: app.path };
    const keywords = Array.from(new Set([...app.searchNames, app.bundleId, ...app.bundleId.split(".")]));

    const alternateQuery = app.searchNames.find((name) => name !== (app.spotlightName || app.name));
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
              <Action title={t("Open in Spotlight")} icon={Icon.Play} onAction={() => handleLaunch(app)} />
              {alternateQuery && (
                <Action
                  title={t("Launch with Alternate Name")}
                  icon={Icon.Text}
                  onAction={() => handleLaunch(app, alternateQuery)}
                />
              )}
              <Action
                title={t("Open iPhone Mirroring")}
                icon={Icon.Mobile}
                shortcut={{ modifiers: ["cmd"], key: "m" }}
                onAction={handleOpenMirroring}
              />
            </ActionPanel.Section>
            <ActionPanel.Section>
              <Action
                title={t("Choose Mirror Folder")}
                icon={Icon.Folder}
                onAction={async () => {
                  try {
                    if (await chooseMirrorFolder(app.path)) await revalidate();
                  } catch (error) {
                    await showToast({
                      style: Toast.Style.Failure,
                      title: t("Could not authorize the mirror folder"),
                      message: String(error),
                    });
                  }
                }}
              />
              <Action.CopyToClipboard
                title={t("Copy Bundle ID")}
                content={app.bundleId}
                shortcut={{ modifiers: ["cmd"], key: "c" }}
              />
              <Action.ShowInFinder
                title={t("Show in Finder")}
                path={app.path}
                shortcut={{ modifiers: ["cmd", "shift"], key: "f" }}
              />
              <Action
                title={t("Refresh iPhone Apps")}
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
    <List isLoading={isLoading} searchBarPlaceholder={t("Search by app name, alias, or bundle ID…")}>
      {recentApps.length > 0 && (
        <List.Section title={t("Recent")} subtitle={String(recentApps.length)}>
          {recentApps.map(renderAppItem)}
        </List.Section>
      )}
      <List.Section
        title={recentApps.length > 0 ? t("All iPhone Apps") : t("iPhone Apps")}
        subtitle={String(otherApps.length)}
      >
        {otherApps.map(renderAppItem)}
      </List.Section>
      {!isLoading && (apps?.length ?? 0) === 0 && (
        <List.EmptyView
          icon={Icon.Mobile}
          title={t("No iPhone Mirroring Apps Found")}
          description={t("Check that iPhone Mirroring is set up and Spotlight shows iPhone apps.")}
          actions={
            <ActionPanel>
              <Action title={t("Open iPhone Mirroring")} icon={Icon.Mobile} onAction={handleOpenMirroring} />
              <Action title={t("Refresh")} icon={Icon.ArrowClockwise} onAction={() => revalidate()} />
            </ActionPanel>
          }
        />
      )}
    </List>
  );
}
