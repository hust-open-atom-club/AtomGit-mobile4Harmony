import { hilog } from '@kit.PerformanceAnalysisKit';

import { AssetSecretStore } from './AssetSecretStore';
import { CredentialStore } from './CredentialStore';

export const TOKEN_ALIAS: string = 'atomgit_mobile_token';

const DOMAIN: number = 0x0000;
const TAG: string = 'AtomGit';

export class TokenCipher implements CredentialStore {
  private readonly store: AssetSecretStore;

  constructor(store?: AssetSecretStore) {
    this.store = store === undefined ? new AssetSecretStore() : store;
  }

  async save(token: string): Promise<void> {
    if (token.length === 0) {
      throw new Error('empty token');
    }
    await this.store.save(TOKEN_ALIAS, token);
    hilog.info(DOMAIN, TAG, '%{public}s', 'token saved to asset store');
  }

  async load(): Promise<string | undefined> {
    return await this.store.load(TOKEN_ALIAS);
  }

  async exists(): Promise<boolean> {
    return (await this.load()) !== undefined;
  }

  async remove(): Promise<void> {
    await this.store.remove(TOKEN_ALIAS);
    hilog.info(DOMAIN, TAG, '%{public}s', 'token removed from asset store');
  }
}
