export interface IPhoneAppInfo {
  bundleId: string;
  name: string;
  spotlightName: string;
  shortName?: string | null;
  searchNames: string[];
  version: string;
  path: string;
  iconPath?: string | null;
  metadataAccessDenied?: boolean;
}

export interface LaunchResult {
  ok: boolean;
  error?: string | null;
  message: string;
  method?: string | null;
}
