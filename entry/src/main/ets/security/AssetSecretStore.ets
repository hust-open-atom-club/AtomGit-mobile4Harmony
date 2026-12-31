import { asset } from '@kit.AssetStoreKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

import { utf8Decode, utf8Encode } from '../common/Codec';

const DOMAIN: number = 0x0000;
const TAG: string = 'AtomGit';

export interface AssetSecretOps {
  add(map: asset.AssetMap): Promise<void>;
  query(query: asset.AssetMap): Promise<Array<asset.AssetMap>>;
  remove(query: asset.AssetMap): Promise<void>;
}

class SystemAssetSecretOps implements AssetSecretOps {
  async add(map: asset.AssetMap): Promise<void> {
    await asset.add(map);
  }

  async query(query: asset.AssetMap): Promise<Array<asset.AssetMap>> {
    return await asset.query(query);
  }

  async remove(query: asset.AssetMap): Promise<void> {
    await asset.remove(query);
  }
}

// Asset Store 属性集中在此定义，避免不同凭据各自拼 tag 导致读取/加密策略不一致
export class AssetSecretStore {
  private readonly ops: AssetSecretOps;

  constructor(ops?: AssetSecretOps) {
    this.ops = ops === undefined ? new SystemAssetSecretOps() : ops;
  }

  async save(alias: string, value: string): Promise<void> {
    if (alias.length === 0 || value.length === 0) {
      throw new Error('empty secret');
    }
    const secret: asset.AssetMap = new Map();
    secret.set(asset.Tag.ALIAS, utf8Encode(alias));
    secret.set(asset.Tag.SECRET, utf8Encode(value));
    secret.set(asset.Tag.REQUIRE_ATTR_ENCRYPTED, true);
    secret.set(asset.Tag.AUTH_TYPE, asset.AuthType.ANY);
    secret.set(asset.Tag.SYNC_TYPE, asset.SyncType.NEVER);
    // 不设 IS_PERSISTENT：需 system_basic 权限，重启后凭据丢失
    secret.set(asset.Tag.CONFLICT_RESOLUTION, asset.ConflictResolution.OVERWRITE);
    try {
      await this.ops.add(secret);
    } catch (err) {
      const be = err as BusinessError;
      hilog.error(DOMAIN, TAG, 'asset add failed for %{public}s: %{public}d',
        alias, be.code ?? -1);
      throw err as Error;
    }
  }

  // 不存在、被撤销、查询失败或内容为空时返回 undefined
  async load(alias: string): Promise<string | undefined> {
    if (alias.length === 0) {
      return undefined;
    }
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, utf8Encode(alias));
    query.set(asset.Tag.RETURN_TYPE, asset.ReturnType.ALL);
    let rows: Array<asset.AssetMap> = [];
    try {
      rows = await this.ops.query(query);
    } catch (err) {
      const be = err as BusinessError;
      hilog.warn(DOMAIN, TAG, 'asset query failed for %{public}s: %{public}d',
        alias, be.code ?? -1);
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
    if (alias.length === 0) {
      return;
    }
    const query: asset.AssetMap = new Map();
    query.set(asset.Tag.ALIAS, utf8Encode(alias));
    try {
      await this.ops.remove(query);
    } catch (err) {
      const be = err as BusinessError;
      hilog.warn(DOMAIN, TAG, 'asset remove failed for %{public}s: %{public}d',
        alias, be.code ?? -1);
    }
  }
}
