import path from 'node:path';
import crypto from 'node:crypto';
import { APP_CONSTANTS, type BitbucketAuthType } from '@bitbucket-pr-approver/shared';
import { CryptoService, type EncryptedData } from './crypto.js';
import { VersionedJsonStore } from './versioned-json-store.js';

export interface BitbucketAccount {
  id: string;
  name: string;
  username?: string;
  authType: BitbucketAuthType;
  tokenPreview: string;
  credentialSource?: 'oauth';
  bitbucketUuid?: string;
  expiresAt?: string;
  createdAt: string;
  updatedAt: string;
}

interface StoredAccount extends BitbucketAccount {
  encryptedToken: EncryptedData;
  encryptedRefreshToken?: EncryptedData;
}

export class AccountStore {
  private readonly store: VersionedJsonStore<StoredAccount[]>;
  private readonly crypt: CryptoService;

  constructor(dataDir: string) {
    this.store = new VersionedJsonStore(path.join(dataDir, 'accounts.json'), 1, () => []);
    this.crypt = new CryptoService(path.join(dataDir, APP_CONSTANTS.STORAGE.SECRET_KEY_FILE));
  }

  list(): BitbucketAccount[] {
    return this.store.read().map(({ encryptedToken: _encryptedToken, encryptedRefreshToken: _encryptedRefreshToken, ...account }) => account);
  }

  get(id: string): BitbucketAccount | null {
    return this.list().find((account) => account.id === id) || null;
  }

  getCredential(id: string): { account: BitbucketAccount; token: string } {
    const item = this.store.read().find((account) => account.id === id);
    if (!item) throw Object.assign(new Error('Bitbucket account not found'), { code: 'ACCOUNT_NOT_FOUND', statusCode: 404 });
    const { encryptedToken, encryptedRefreshToken: _encryptedRefreshToken, ...account } = item;
    return { account, token: this.crypt.decrypt(encryptedToken) };
  }

  save(
    input: {
      name: string;
      username?: string;
      authType: BitbucketAuthType;
      token?: string;
      cookie?: string;
      csrfToken?: string;
    },
    id?: string
  ): BitbucketAccount {
    if (!input || typeof input.name !== 'string' || typeof input.authType !== 'string' ||
        (input.username !== undefined && typeof input.username !== 'string') ||
        (input.token !== undefined && typeof input.token !== 'string') ||
        (input.cookie !== undefined && typeof input.cookie !== 'string') ||
        (input.csrfToken !== undefined && typeof input.csrfToken !== 'string')) {
      throw Object.assign(new Error('Account name, auth type, and token must be valid strings'), { code: 'VALIDATION_ERROR', statusCode: 400 });
    }
    const now = new Date().toISOString();
    const items = this.store.read();
    const existing = id ? items.find((item) => item.id === id) : undefined;
    if (id && !existing) throw Object.assign(new Error('Bitbucket account not found'), { code: 'ACCOUNT_NOT_FOUND', statusCode: 404 });
    const name = input.name.trim();
    if (existing?.credentialSource === 'oauth') {
      throw Object.assign(new Error('OAuth accounts must be reconnected through Bitbucket'), { code: 'OAUTH_RECONNECT_REQUIRED', statusCode: 409 });
    }
    const username = input.username?.trim() || undefined;
    if (!name || name.length > 100 || (username && username.length > 320) || !['basic', 'bearer', 'session'].includes(input.authType) ||
        (input.authType === 'basic' && !username)) {
      throw Object.assign(new Error('Invalid account name, username, or auth type'), { code: 'VALIDATION_ERROR', statusCode: 400 });
    }

    // Determine the raw token string
    let token = input.token?.trim();
    if (input.authType === 'session') {
      if (input.cookie !== undefined || input.csrfToken !== undefined) {
        const cookie = input.cookie?.trim() || '';
        const csrfToken = input.csrfToken?.trim() || '';
        if (cookie || csrfToken) {
          // A cookie only works with the CSRF token issued beside it; never store half a session.
          if (!cookie || !csrfToken) {
            throw Object.assign(new Error('Session cookie and CSRF token are required together'), { code: 'VALIDATION_ERROR', statusCode: 400 });
          }
          token = JSON.stringify({ cookie, csrfToken });
        }
      }
    }

    const maxBytes = input.authType === 'session' ? 16384 : 318;
    if (!existing && !token) {
      throw Object.assign(new Error(input.authType === 'session' ? 'Session cookie and CSRF token are required' : 'Token is required'), { code: 'VALIDATION_ERROR', statusCode: 400 });
    }
    if (token !== undefined && (!token.trim() || Buffer.byteLength(token, 'utf8') > maxBytes)) {
      throw Object.assign(new Error(`Invalid account token (maximum ${maxBytes} UTF-8 bytes)`), { code: 'VALIDATION_ERROR', statusCode: 400 });
    }

    const tokenPreview = token
      ? (input.authType === 'session' ? 'Session auth (cookie + CSRF)' : CryptoService.maskToken(token))
      : existing!.tokenPreview;

    const account: StoredAccount = {
      id: existing?.id || crypto.randomUUID(),
      name,
      username,
      authType: input.authType,
      tokenPreview,
      encryptedToken: token ? this.crypt.encrypt(token) : existing!.encryptedToken,
      createdAt: existing?.createdAt || now,
      updatedAt: now,
    };
    this.store.write(existing ? items.map((item) => item.id === id ? account : item) : [...items, account]);
    const { encryptedToken: _encryptedToken, encryptedRefreshToken: _encryptedRefreshToken, ...view } = account;
    return view;
  }

  saveOAuth(input: { id?: string; name: string; bitbucketUuid: string; accessToken: string; refreshToken: string; expiresAt: string }): BitbucketAccount {
    const items = this.store.read();
    const existing = input.id
      ? items.find((item) => item.id === input.id)
      : items.find((item) => item.credentialSource === 'oauth' && item.bitbucketUuid === input.bitbucketUuid);
    if (input.id && (!existing || existing.credentialSource !== 'oauth')) {
      throw Object.assign(new Error('OAuth account not found'), { code: 'ACCOUNT_NOT_FOUND', statusCode: 404 });
    }
    if (existing?.bitbucketUuid && existing.bitbucketUuid !== input.bitbucketUuid) {
      throw Object.assign(new Error('Bitbucket identity does not match this account'), { code: 'OAUTH_IDENTITY_MISMATCH', statusCode: 409 });
    }
    const now = new Date().toISOString();
    const account: StoredAccount = {
      id: existing?.id || crypto.randomUUID(), name: input.name.slice(0, 100),
      authType: 'bearer', credentialSource: 'oauth', bitbucketUuid: input.bitbucketUuid,
      tokenPreview: 'OAuth connected', encryptedToken: this.crypt.encrypt(input.accessToken),
      encryptedRefreshToken: this.crypt.encrypt(input.refreshToken), expiresAt: input.expiresAt,
      createdAt: existing?.createdAt || now, updatedAt: now,
    };
    this.store.write(existing ? items.map((item) => item.id === existing.id ? account : item) : [...items, account]);
    const { encryptedToken: _encryptedToken, encryptedRefreshToken: _encryptedRefreshToken, ...view } = account;
    return view;
  }

  getOAuthRefreshToken(id: string): string {
    const account = this.store.read().find((item) => item.id === id && item.credentialSource === 'oauth');
    if (!account?.encryptedRefreshToken) throw Object.assign(new Error('Reconnect this Bitbucket account'), { code: 'OAUTH_RECONNECT_REQUIRED', statusCode: 409 });
    return this.crypt.decrypt(account.encryptedRefreshToken);
  }

  rotateOAuthTokens(id: string, accessToken: string, refreshToken: string, expiresAt: string): void {
    const items = this.store.read();
    const account = items.find((item) => item.id === id && item.credentialSource === 'oauth');
    if (!account) throw Object.assign(new Error('OAuth account not found'), { code: 'ACCOUNT_NOT_FOUND', statusCode: 404 });
    this.store.write(items.map((item) => item.id === id ? {
      ...item, encryptedToken: this.crypt.encrypt(accessToken),
      encryptedRefreshToken: this.crypt.encrypt(refreshToken), expiresAt, updatedAt: new Date().toISOString(),
    } : item));
  }

  delete(id: string): boolean {
    const items = this.store.read();
    if (!items.some((item) => item.id === id)) return false;
    this.store.write(items.filter((item) => item.id !== id));
    return true;
  }
}
