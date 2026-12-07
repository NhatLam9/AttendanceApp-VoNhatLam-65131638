export class ApiError extends Error {
  readonly response: Response
  readonly status: number

  constructor(response: Response) {
    super(`HTTP ${response.status}`)
    this.response = response
    this.status = response.status
  }
}

export async function request(path: string, options?: RequestInit): Promise<Response> {
  const response = await fetch(`/api/${path}`, { ...options, cache: 'no-store' })
  if (!response.ok) throw new ApiError(response)
  return response
}
