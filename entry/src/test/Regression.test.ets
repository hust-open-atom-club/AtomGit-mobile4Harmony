import { describe, it, expect } from '@ohos/hypium';

import { ApiError, ApiErrorKind } from '../main/ets/common/ApiError';
import { OffsetPageRequest, Page } from '../main/ets/common/Pager';
import { WorkflowRunDto } from '../main/ets/model/Dtos';
import { RepoEntry, RepoSummary } from '../main/ets/model/Entities';
import { toCheckRun } from '../main/ets/model/Mappers';
import {
  buildRequestOptions,
  defaultConfig,
  isRedirectBlockedError,
  shouldInvalidateSession,
  toTransportApiError
} from '../main/ets/network/HttpClient';
import { HttpMethod } from '../main/ets/network/NetworkPolicy';
import { RequestSpec, buildHeaders, isAuthenticatedRequest } from '../main/ets/network/RequestSpec';
import { AccountGuard } from '../main/ets/security/TokenEnvelope';
import { CacheCleaner } from '../main/ets/storage/StoragePorts';
import { LoadState, SessionStore } from '../main/ets/viewmodel/SessionStore';
import { RepoBrowseStore } from '../main/ets/viewmodel/RepoBrowseStore';
import {
  FakeCacheCleaner,
  FakeCredentialStore,
  FakeRepository,
  FakeSettingsCleaner,
  fakeRepo,
  unauthorized
} from './fakes/Fakes';

class PagedRepository extends FakeRepository {
  async myRepos(request: OffsetPageRequest): Promise<Page<RepoSummary>> {
    this.requestedPages.push(request.page);
    await Promise.resolve();
    const items: RepoSummary[] = request.page === 1
      ? [fakeRepo('o/a'), fakeRepo('o/b')]
      : [fakeRepo('o/c')];
    const next = request.page < 2
      ? new OffsetPageRequest(request.page + 1, request.perPage) : undefined;
    return new Page<RepoSummary>(items, request, next);
  }
}

class DetailFailureRepository extends FakeRepository {
  failDetail: boolean = false;

  async repoDetail(owner: string, repo: string): Promise<RepoSummary> {
    this.calls.push('repoDetail');
    if (this.failDetail) {
      throw unauthorized();
    }
    return fakeRepo(owner + '/' + repo);
  }
}

class GuardAwareCleaner implements CacheCleaner {
  guard: AccountGuard;
  cleared: number = 0;
  seenLoggedIn: boolean = false;

  constructor(guard: AccountGuard) {
    this.guard = guard;
  }

  async clearCurrentAccount(): Promise<void> {
    this.cleared++;
    this.seenLoggedIn = this.guard.isLoggedIn();
  }
}

function makeSession(repo: FakeRepository, cred: FakeCredentialStore,
  cache: CacheCleaner, guard: AccountGuard): SessionStore {
  return new SessionStore(repo, cred, cache, new FakeSettingsCleaner(), guard);
}

function settle(): Promise<void> {
  return new Promise<void>((resolve) => {
    setTimeout(() => resolve(), 10);
  });
}

export default function regressionTest() {
  describe('Regression', () => {
    it('transport_error_keeps_the_api_error_kind', 0, () => {
      const classified = new ApiError(ApiErrorKind.Unauthorized, 401, 0, 'unauthorized', '', '/user');
      const wrapped = toTransportApiError(classified, 'https://api.atomgit.com/api/v5/user');
      expect(wrapped.kind).assertEqual(ApiErrorKind.Unauthorized);
      expect(wrapped.status).assertEqual(401);
      expect(wrapped.requiresReLogin()).assertTrue();
    });

    it('restore_keeps_the_token_on_a_transient_failure', 0, () => {
      const repo = new FakeRepository();
      repo.userResult = new ApiError(ApiErrorKind.Network, 0, 0, 'offline', '', '/user');
      const cred = new FakeCredentialStore();
      cred.value = 'token-1';
      const session = makeSession(repo, cred, new FakeCacheCleaner(), new AccountGuard());
      return session.restore().then((ok: boolean) => {
        expect(ok).assertFalse();
        expect(cred.value).assertEqual('token-1');
        expect(cred.removedCount).assertEqual(0);
        expect(session.state).assertEqual(LoadState.Error);
        expect(session.needReLogin).assertFalse();
      });
    });

    it('restore_drops_the_token_when_unauthorized', 0, () => {
      const repo = new FakeRepository();
      repo.userResult = unauthorized();
      const cred = new FakeCredentialStore();
      cred.value = 'token-1';
      const session = makeSession(repo, cred, new FakeCacheCleaner(), new AccountGuard());
      return session.restore().then((ok: boolean) => {
        expect(ok).assertFalse();
        expect(cred.value === undefined).assertTrue();
        expect(cred.removedCount).assertEqual(1);
        expect(session.needReLogin).assertTrue();
      });
    });

    it('logout_clears_the_cache_while_the_account_is_set', 0, () => {
      const guard = new AccountGuard();
      guard.setAccount('acc-1');
      const cache = new GuardAwareCleaner(guard);
      const cred = new FakeCredentialStore();
      cred.value = 'token-1';
      const session = makeSession(new FakeRepository(), cred, cache, guard);
      return session.logout().then(() => {
        expect(cache.cleared).assertEqual(1);
        expect(cache.seenLoggedIn).assertTrue();
        expect(guard.isLoggedIn()).assertFalse();
      });
    });

    it('workflow_runs_get_distinct_identities', 0, () => {
      const first: WorkflowRunDto = { workflow_run_id: 'run-a', status: 'COMPLETED', title: 'build' };
      const second: WorkflowRunDto = { workflow_run_id: 'run-b', status: 'COMPLETED', title: 'test' };
      const a = toCheckRun(first);
      const b = toCheckRun(second);
      expect(a.id).assertEqual('run-a');
      expect(b.id).assertEqual('run-b');
      expect(a.id === b.id).assertFalse();
    });

    it('concurrent_page_loads_append_once', 0, () => {
      const repo = new PagedRepository();
      const cred = new FakeCredentialStore();
      cred.value = 'token-1';
      const session = makeSession(repo, cred, new FakeCacheCleaner(), new AccountGuard());
      return session.restore().then(() => {
        expect(session.repos.length).assertEqual(2);
        const first = session.loadRepos();
        const second = session.loadRepos();
        return Promise.all([first, second]);
      }).then(() => {
        expect(repo.requestedPages.length).assertEqual(2);
        expect(session.repos.length).assertEqual(3);
        const seen = new Set<string>();
        session.repos.forEach((r: RepoSummary) => {
          seen.add(r.fullName);
        });
        expect(seen.size).assertEqual(3);
      });
    });

    it('opening_another_repo_clears_the_previous_one', 0, () => {
      const repo = new DetailFailureRepository();
      repo.dirResult = [new RepoEntry('file', 'README.md', 'README.md', 10)];
      const store = new RepoBrowseStore(repo);
      return store.open('o', 'a').then(() => {
        expect(store.repo === undefined).assertFalse();
        repo.failDetail = true;
        return store.open('o', 'b');
      }).then(() => {
        expect(store.repo === undefined).assertTrue();
        expect(store.entries.length).assertEqual(0);
        expect(store.checks.length).assertEqual(0);
        expect(store.errorMessage.length > 0).assertTrue();
      });
    });

    it('successful_navigation_clears_the_previous_error', 0, () => {
      const repo = new FakeRepository();
      repo.dirResult = unauthorized();
      const store = new RepoBrowseStore(repo);
      return store.open('o', 'a').then(() => {
        expect(store.errorMessage.length > 0).assertTrue();
        repo.dirResult = [new RepoEntry('file', 'README.md', 'README.md', 10)];
        return store.enterDir('');
      }).then(() => {
        expect(store.errorMessage).assertEqual('');
        expect(store.state).assertEqual(LoadState.Ready);
      });
    });
  });

  describe('RedirectGuard', () => {
    const USER_PATH = '/user';

    it('authenticated_requests_disable_platform_redirects', 0, () => {
      const headers: Record<string, string> = { 'Accept': 'application/json' };
      headers['Authorization'] = 'Bearer token-1';
      const authed = buildRequestOptions(HttpMethod.GET, undefined, headers, defaultConfig(), true);
      expect(authed.maxRedirects).assertEqual(0);
      const anonymous = buildRequestOptions(HttpMethod.GET, undefined,
        { 'Accept': 'application/json' }, defaultConfig(), false);
      expect(anonymous.maxRedirects === undefined).assertTrue();
    });

    it('redirect_guard_ignores_authorization_header_casing', 0, () => {
      const lower: Record<string, string> = { 'Accept': 'application/json' };
      lower['authorization'] = 'Bearer token-1';
      const opts = buildRequestOptions(HttpMethod.GET, undefined, lower, defaultConfig(), true);
      expect(opts.maxRedirects).assertEqual(0);
      const anonymous = buildRequestOptions(HttpMethod.GET, undefined, lower, defaultConfig(), false);
      expect(anonymous.maxRedirects === undefined).assertTrue();
    });

    it('authenticated_request_is_decided_from_the_spec', 0, () => {
      const authedSpec = new RequestSpec(HttpMethod.GET, USER_PATH, [], false, true);
      expect(isAuthenticatedRequest(authedSpec, 'token-1')).assertTrue();
      expect(buildHeaders(authedSpec, 'token-1')['Authorization']).assertEqual('Bearer token-1');
      expect(isAuthenticatedRequest(authedSpec, undefined)).assertFalse();
      expect(isAuthenticatedRequest(authedSpec, '')).assertFalse();
      const anonSpec = new RequestSpec(HttpMethod.GET, USER_PATH, [], false, false);
      expect(isAuthenticatedRequest(anonSpec, 'token-1')).assertFalse();
    });

    it('platform_redirect_blocked_error_is_recognized', 0, () => {
      class BlockedError {
        code: number = 2300047;
        message: string = 'too many redirects';
      }
      class OtherError {
        code: number = 2300006;
        message: string = 'other';
      }
      expect(isRedirectBlockedError(new BlockedError())).assertTrue();
      expect(isRedirectBlockedError(new OtherError())).assertFalse();
      expect(isRedirectBlockedError(new ApiError(ApiErrorKind.Network, 0, 0, 'x', '', ''))).assertFalse();
    });
  });

  describe('UnauthorizedSession', () => {
    const RELOGIN_MESSAGE = '登录已失效，请重新登录';

    it('invalidation_clears_credentials_and_returns_to_login', 0, () => {
      const repo = new FakeRepository();
      const cred = new FakeCredentialStore();
      cred.value = 'token-1';
      const guard = new AccountGuard();
      const cache = new GuardAwareCleaner(guard);
      const session = makeSession(repo, cred, cache, guard);
      return session.login('token-1').then(() => {
        expect(session.repos.length > 0).assertTrue();
        return session.invalidateSession('/user/repos');
      }).then(() => {
        expect(session.loggedIn).assertFalse();
        expect(session.user === undefined).assertTrue();
        expect(session.repos.length).assertEqual(0);
        expect(guard.isLoggedIn()).assertFalse();
        expect(cred.value === undefined).assertTrue();
        expect(cred.removedCount).assertEqual(1);
        expect(cache.cleared).assertEqual(1);
        expect(cache.seenLoggedIn).assertTrue();
        expect(session.state).assertEqual(LoadState.Idle);
        expect(session.needReLogin).assertTrue();
        expect(session.errorMessage).assertEqual(RELOGIN_MESSAGE);
      });
    });

    it('concurrent_401s_invalidate_the_session_exactly_once', 0, () => {
      const cred = new FakeCredentialStore();
      cred.value = 'token-1';
      const guard = new AccountGuard();
      const cache = new FakeCacheCleaner();
      const session = makeSession(new FakeRepository(), cred, cache, guard);
      return session.login('token-1').then(() => {
        session.onUnauthorized('/user/repos');
        session.onUnauthorized('/user');
        return settle();
      }).then(() => {
        expect(session.loggedIn).assertFalse();
        expect(cred.removedCount).assertEqual(1);
        expect(cache.cleared).assertEqual(1);
        session.onUnauthorized('/user/orgs');
        return settle();
      }).then(() => {
        expect(cred.removedCount).assertEqual(1);
        expect(cache.cleared).assertEqual(1);
        expect(session.needReLogin).assertTrue();
        expect(session.errorMessage).assertEqual(RELOGIN_MESSAGE);
        expect(guard.isLoggedIn()).assertFalse();
      });
    });

    it('invalidation_is_a_no_op_when_not_logged_in', 0, () => {
      const cred = new FakeCredentialStore();
      cred.value = 'token-1';
      const cache = new FakeCacheCleaner();
      const session = makeSession(new FakeRepository(), cred, cache, new AccountGuard());
      return session.invalidateSession('/user').then(() => {
        expect(cred.removedCount).assertEqual(0);
        expect(cache.cleared).assertEqual(0);
        expect(session.loggedIn).assertFalse();
        expect(session.needReLogin).assertFalse();
      });
    });

    it('only_authenticated_401_responses_invalidate_the_session', 0, () => {
      expect(shouldInvalidateSession(true, ApiErrorKind.Unauthorized)).assertTrue();
      expect(shouldInvalidateSession(false, ApiErrorKind.Unauthorized)).assertFalse();
      expect(shouldInvalidateSession(true, ApiErrorKind.Forbidden)).assertFalse();
      expect(shouldInvalidateSession(true, ApiErrorKind.ServerError)).assertFalse();
    });
  });
}
