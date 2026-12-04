import { asset } from '@kit.AssetStoreKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

import { utf8Decode, utf8Encode } from '../common/Codec';

const DOMAIN: number = 0x0000;
const TAG: string = 'AtomGit';

export class AssetSecretStore {
  async save(alias: string, value: string): Promise<void> {
    const secret: asset.AssetMap = new Map();
    secret.set(asset.Tag.ALIAS, utf8Encode(alias));
    secret.set(asset.Tag.SECRET, utf8Encode(value));
    secret.set(asset.Tag.SYNC_TYPE, asset.SyncType.NEVER);
    secret.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE);
    try {
      await asset.add(secret);
    } catch (err) {
      const be = err as BusinessError;
      hilog.error(DOMAIN, TAG, 'asset add failed for %{public}s: %{public}d %{public}s',
        alias, be.code ?? -1, be.message ?? '');
      throw err as Error;
    }
  }

    async load(alias: string): Promise<string | undefined> {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, utf8Encode(alias));
    query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
    let rows: Array<asset.AssetMap> = [];
    try {
      rows = await asset.query(query);
    } catch (err) {
      const be = err as BusinessError;
      hilog.warn(DOMAIN, TAG, 'asset query failed for %{public}s: %{public}d %{public}s',
        alias, be.code ?? -1, be.message ?? '');
      return undefined;
    }
    if (rows === undefined || rows.length === 0) {
      return undefined;
    }
    const secret = rows[0].get(asset.Tag.SECRET);
    if (secret === undefined || !(secret instanceof Uint8Array)) {
      return undefined;
    }
    const value = utf8Decode(secret);
    return value.length === 0 ? undefined : value;
  }

  async remove(alias: string): Promise<void> {
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, utf8Encode(alias));
    try {
      await asset.remove(query);
    } catch (err) {
      const be = err as BusinessError;
      hilog.warn(DOMAIN, TAG, 'asset remove failed for %{public}s: %{public}d',
        alias, be.code ?? -1);
    }
  }
}
