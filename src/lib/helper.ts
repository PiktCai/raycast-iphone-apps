import { environment, getPreferenceValues } from "@raycast/api";
import { execFile, execFileSync } from "node:child_process";
import fs from "node:fs";
import path from "node:path";
import { promisify } from "node:util";
import { IPhoneAppInfo, LaunchResult } from "../types";

const execFileAsync = promisify(execFile);

interface Preferences {
  launchDelayMs?: string;
}

export function getHelperPath(): string {
  const helperPath = path.join(environment.assetsPath, "iphone-apps-helper");
  try {
    fs.chmodSync(helperPath, 0o755);
  } catch {
    // Ignore if already executable or read-only
  }
  return helperPath;
}

type Message = keyof (typeof import("../../assets/localizations.json"))["zh-Hans"];
let interfaceStrings: Partial<Record<Message, string>> | undefined;

export function t(english: Message): string {
  if (!interfaceStrings) {
    try {
      interfaceStrings = JSON.parse(execFileSync(getHelperPath(), ["ui-strings"], { encoding: "utf8", timeout: 2000 }));
    } catch {
      interfaceStrings = {};
    }
  }
  return interfaceStrings?.[english] ?? english;
}

export function getIconCacheDir(): string {
  return path.join(environment.supportPath, "icons");
}

const bookmarkPath = path.join(environment.supportPath, "mirror-folder.bookmark");

export async function chooseMirrorFolder(appPath: string) {
  try {
    const { stdout } = await execFileAsync(getHelperPath(), ["choose-folder", appPath, bookmarkPath]);
    return stdout.trim() === "saved";
  } catch (error) {
    throw new Error((error as { stderr?: string }).stderr?.trim() || t("Could not authorize the mirror folder"));
  }
}

export async function listIPhoneApps(): Promise<IPhoneAppInfo[]> {
  const helperPath = getHelperPath();
  const iconDir = getIconCacheDir();
  const { stdout } = await execFileAsync(helperPath, ["list", "--icon-dir", iconDir, "--bookmark", bookmarkPath], {
    maxBuffer: 10 * 1024 * 1024,
  });
  return JSON.parse(stdout) as IPhoneAppInfo[];
}

export async function checkAccessibilityTrusted(): Promise<boolean> {
  const helperPath = getHelperPath();
  try {
    const { stdout } = await execFileAsync(helperPath, ["check-ax"]);
    const parsed = JSON.parse(stdout) as { trusted: boolean };
    return parsed.trusted;
  } catch {
    return false;
  }
}

export async function launchIPhoneApp(
  app: IPhoneAppInfo,
  query = app.spotlightName || app.name,
): Promise<LaunchResult> {
  const helperPath = getHelperPath();
  const prefs = getPreferenceValues<Preferences>();
  const delayMs = Number.parseInt(prefs.launchDelayMs ?? "450", 10);
  const validDelay = Number.isFinite(delayMs) && delayMs >= 150 ? delayMs : 450;

  const args = ["launch", "--name", query, "--delay", String(validDelay)];
  for (const alt of app.searchNames) {
    if (alt && alt !== query) {
      args.push("--alt-name", alt);
    }
  }

  try {
    const { stdout } = await execFileAsync(helperPath, args, { timeout: 16_000 + 3 * validDelay });
    return JSON.parse(stdout) as LaunchResult;
  } catch (err: unknown) {
    const execErr = err as { stdout?: string; stderr?: string; message?: string };
    if (execErr.stdout) {
      try {
        return JSON.parse(execErr.stdout) as LaunchResult;
      } catch {
        // Fall through to generic error
      }
    }
    return {
      ok: false,
      error: "EXEC_FAILED",
      message: execErr.stderr || execErr.message || t("Failed to execute helper"),
    };
  }
}
