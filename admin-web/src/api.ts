export class ApiError extends Error {
  readonly status: number

  constructor(status: number) {
    super(`HTTP ${status}`)
    this.status = status
  }
}

export async function request(path: string, options?: RequestInit): Promise<Response> {
  const response = await fetch(`/api/${path}`, { ...options, cache: 'no-store' })
  if (!response.ok) throw new ApiError(response.status)
  return response
}
