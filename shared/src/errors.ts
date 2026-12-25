// Коди помилок HTTP-запитів. Відповідь має вигляд { error: ApiErrorCode }.
export type ApiErrorCode =
  | "invalid_data"
  | "email_taken"
  | "invalid_credentials"
  | "unauthorized"
  | "pairing_not_found"
  | "device_not_found"
  | "template_not_found"
  | "quiz_not_found"
  | "session_active"
  | "session_not_found"
  | "session_full"
  | "name_taken"
  | "assistant_disabled" // у .env немає ключа для ШІ-помічника
  | "assistant_limit"
  | "assistant_failed"
  | "too_many_attempts"
  | "internal_error";
