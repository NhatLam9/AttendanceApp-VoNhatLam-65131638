import { request } from './api'

export type Credentials = { username: string; password: string }

export type Tokens = {
  accessToken: string
  refreshToken: string
  expiresIn: number
}

export type Profile = {
  employeeId: string
  username: string
  role: string
  permissions: string[]
  fullName: string
  employeeCode: string
  departmentName: string | null
  positionName: string | null
}

function post(path: string, body: object, accessToken?: string) {
  return request(`auth/${path}`, {
    method: 'POST',
    headers: { 'Content-Type': 'application/json', ...(accessToken ? { Authorization: `Bearer ${accessToken}` } : {}) },
    body: JSON.stringify(body),
  })
}

export async function login(credentials: Credentials): Promise<Tokens> {
  return readTokens(await post('login', credentials))
}

export async function getProfile(accessToken: string): Promise<Profile> {
  return (await request('auth/me', {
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

export type PasswordValues = { newPassword: string; confirmPassword: string }
type PasswordResult = { emailQueued: boolean }

export async function changePassword(accessToken: string, payload: PasswordValues & { currentPassword: string }): Promise<PasswordResult> {
  return (await post('password/change', payload, accessToken)).json()
}

export async function requestPasswordReset(username: string, email: string) {
  await post('password/forgot', { username, email })
}

export async function resetPassword(payload: PasswordValues & { username: string; code: string }): Promise<PasswordResult> {
  return (await post('password/reset', payload)).json()
}
