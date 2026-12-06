export type Credentials = { username: string; password: string }

export type Tokens = {
  accessToken: string
  refreshToken: string
  expiresIn: number
}

export type Profile = { employeeId: string; username: string; role: string }

export class AuthError extends Error {
  readonly status: number

  constructor(status: number) {
    super(`HTTP ${status}`)
    this.status = status
  }
}

async function request(path: string, options?: RequestInit): Promise<Response> {
  const response = await fetch(`/api/auth/${path}`, { ...options, cache: 'no-store' })
  if (!response.ok) throw new AuthError(response.status)
  return response
}

function post(path: string, body: object) {
  return request(path, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json' },
    body: JSON.stringify(body),
  })
}

export async function login(credentials: Credentials): Promise<Tokens> {
  return readTokens(await post('login', credentials))
}

export async function getProfile(accessToken: string): Promise<Profile> {
  return (await request('me', {
    headers: { Authorization: `Bearer ${accessToken}` },
  })).json()
}

export async function refresh(refreshToken: string): Promise<Tokens> {
  return readTokens(await post('refresh', { refreshToken }))
}

async function readTokens(response: Response): Promise<Tokens> {
  const tokens: Tokens = await response.json()
  if (
    !tokens.accessToken || !tokens.refreshToken ||
    !Number.isFinite(tokens.expiresIn) || tokens.expiresIn <= 0
  ) {
    throw new Error('Invalid authentication response')
  }
  return tokens
}

export async function logout(refreshToken: string): Promise<void> {
  await post('logout', { refreshToken })
}
