import { describe, it, expect } from '@ohos/hypium';
import { asset } from '@kit.AssetStoreKit';

import { utf8Decode, utf8Encode } from '../main/ets/common/Codec';
import { AssetSecretOps, AssetSecretStore } from '../main/ets/security/AssetSecretStore';
import { TOKEN_ALIAS, TokenCipher } from '../main/ets/security/TokenCipher';

class FakeAssetOps implements AssetSecretOps {
  added: asset.AssetMap[] = [];
  queries: asset.AssetMap[] = [];
  removals: asset.AssetMap[] = [];
  rows: Array<asset.AssetMap> = [];
  addError: Error | undefined = undefined;
  queryError: Error | undefined = undefined;
  removeError: Error | undefined = undefined;

  async add(map: asset.AssetMap): Promise<void> {
    this.added.push(map);
    if (this.addError !== undefined) {
      throw this.addError;
    }
  }

  async query(query: asset.AssetMap): Promise<Array<asset.AssetMap>> {
    this.queries.push(query);
    if (this.queryError !== undefined) {
      throw this.queryError;
    }
    return this.rows;
  }

  async remove(query: asset.AssetMap): Promise<void> {
    this.removals.push(query);
    if (this.removeError !== undefined) {
      throw this.removeError;
    }
  }
}

function rowWith(value: Object | undefined): asset.AssetMap {
  const row: asset.AssetMap = new Map();
  if (value !== undefined) {
    row.set(asset.Tag.SECRET, value as asset.Value);
  }
  return row;
}

export default function assetSecretStoreTest() {
  describe('AssetSecretStore', () => {
    it('save_preserves_canonical_asset_tags', 0, () => {
      const ops = new FakeAssetOps();
      const store = new AssetSecretStore(ops);
      return store.save('alias-a', 'secret-token').then(() => {
        expect(ops.added.length).assertEqual(1);
        const map = ops.added[0];
        expect(utf8Decode(map.get(asset.Tag.ALIAS) as Uint8Array)).assertEqual('alias-a');
        expect(utf8Decode(map.get(asset.Tag.SECRET) as Uint8Array)).assertEqual('secret-token');
        expect(map.get(asset.Tag.REQUIRE_ATTR_ENCRYPTED)).assertEqual(true);
        expect(map.get(asset.Tag.AUTH_TYPE)).assertEqual(asset.AuthType.ANY);
        expect(map.get(asset.Tag.SYNC_TYPE)).assertEqual(asset.SyncType.NEVER);
        expect(map.get(asset.Tag.CONFLICT_RESOLUTION)).assertEqual(asset.ConflictResolution.OVERWRITE);
        expect(map.has(asset.Tag.IS_PERSISTENT)).assertFalse();
      });
    });

    it('save_rejects_empty_alias_or_value', 0, () => {
      const ops = new FakeAssetOps();
      const store = new AssetSecretStore(ops);
      return store.save('', 'x').then(() => {
        throw new Error('expected empty alias rejection');
      }, () => {
        return store.save('a', '');
      }).then(() => {
        throw new Error('expected empty value rejection');
      }, () => {
        expect(ops.added.length).assertEqual(0);
      });
    });

    it('save_propagates_backend_failure', 0, () => {
      const ops = new FakeAssetOps();
      ops.addError = new Error('add denied');
      const store = new AssetSecretStore(ops);
      return store.save('a', 'b').then(() => {
        throw new Error('expected save failure');
      }, (err: Error) => {
        expect(err.message).assertEqual('add denied');
      });
    });

    it('load_returns_value_and_handles_missing_or_bad_rows', 0, () => {
      const ops = new FakeAssetOps();
      ops.rows = [rowWith(utf8Encode('tok-中文'))];
      const store = new AssetSecretStore(ops);
      return store.load('a').then((v) => {
        expect(v).assertEqual('tok-中文');
        expect(utf8Decode(ops.queries[0].get(asset.Tag.ALIAS) as Uint8Array)).assertEqual('a');
        ops.rows = [];
        return store.load('a');
      }).then((v) => {
        expect(v).assertUndefined();
        ops.rows = [rowWith('not-bytes')];
        return store.load('a');
      }).then((v) => {
        expect(v).assertUndefined();
        ops.rows = [rowWith(utf8Encode(''))];
        return store.load('a');
      }).then((v) => {
        expect(v).assertUndefined();
      });
    });

    it('load_swallows_query_errors_to_undefined', 0, () => {
      const ops = new FakeAssetOps();
      ops.queryError = new Error('locked');
      const store = new AssetSecretStore(ops);
      return store.load('a').then((v) => {
        expect(v).assertUndefined();
      });
    });

    it('remove_is_idempotent_and_uses_alias_query', 0, () => {
      const ops = new FakeAssetOps();
      ops.removeError = new Error('not found');
      const store = new AssetSecretStore(ops);
      return store.remove('a').then(() => {
        expect(ops.removals.length).assertEqual(1);
        expect(utf8Decode(ops.removals[0].get(asset.Tag.ALIAS) as Uint8Array)).assertEqual('a');
      });
    });
  });

  describe('TokenCipher', () => {
    it('delegates_to_shared_store_under_token_alias', 0, () => {
      const ops = new FakeAssetOps();
      ops.rows = [rowWith(utf8Encode('my-pat'))];
      const store = new AssetSecretStore(ops);
      const cipher = new TokenCipher(store);
      return cipher.save('my-pat').then(() => {
        expect(utf8Decode(ops.added[0].get(asset.Tag.ALIAS) as Uint8Array)).assertEqual(TOKEN_ALIAS);
        return cipher.load();
      }).then((loaded) => {
        expect(loaded).assertEqual('my-pat');
        return cipher.exists();
      }).then((exists) => {
        expect(exists).assertTrue();
        return cipher.remove();
      }).then(() => {
        expect(utf8Decode(ops.removals[0].get(asset.Tag.ALIAS) as Uint8Array)).assertEqual(TOKEN_ALIAS);
      });
    });

    it('save_rejects_empty_token_before_backend', 0, () => {
      const ops = new FakeAssetOps();
      const cipher = new TokenCipher(new AssetSecretStore(ops));
      return cipher.save('').then(() => {
        throw new Error('expected empty token rejection');
      }, (err: Error) => {
        expect(err.message).assertEqual('empty token');
        expect(ops.added.length).assertEqual(0);
      });
    });
  });
}
