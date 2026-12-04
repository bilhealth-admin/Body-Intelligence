import {
  type BilProductionLocaleTag,
  resolveBilLocale,
} from "../_shared/bcp47.ts";

export const labelPurpose = "nutrition_label_ocr";
export const labelIntegrityAction = "read-nutrition-label";
export const labelPolicyVersion = "1";
export const maxLabelImageBytes = 2 * 1024 * 1024;
export const maxLabelRequestBytes = 2 * Math.ceil(maxLabelImageBytes / 3) * 4 +
  4096;

const requestKey = /^[A-Za-z0-9_-]{16,96}$/;
const sha256 = /^[a-f0-9]{64}$/;
const base64 = /^[A-Za-z0-9+/]+={0,2}$/;
const grantId =
  /^[0-9a-f]{8}-[0-9a-f]{4}-[1-5][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i;

export const printedLabelFields = [
  "product_name",
  "arabic_name",
  "barcode",
  "basis",
  "printed_serving_weight",
  "package_servings",
  "energy",
  "protein",
  "carbohydrates",
  "fat",
  "fiber",
  "sodium",
  "salt",
  "potassium",
  "calcium",
  "magnesium",
  "sugar",
  "phosphorus",
  "iron",
  "vitamin_c",
  "saturated_fat",
  "polyunsaturated_fat",
  "monounsaturated_fat",
  "trans_fat",
  "cholesterol",
  "vitamin_a",
  "total_carbohydrates",
  "net_carbohydrates",
  "preparation_state",
] as const;
export type PrintedLabelField = typeof printedLabelFields[number];
const fieldSet = new Set<string>(printedLabelFields);

export type LabelJson = Record<string, unknown>;
export type LabelMime = "image/jpeg" | "image/png" | "image/webp";

export interface LabelImage {
  readonly mime_type: LabelMime;
  readonly image_base64: string;
  readonly image_sha256: string;
}

export interface LabelInput {
  readonly requestId: string;
  readonly locale: BilProductionLocaleTag;
  readonly images: readonly LabelImage[];
  readonly integrityBody: LabelJson;
}

export interface PrintedLabelReading {
  readonly field: PrintedLabelField;
  readonly raw_text: string;
  readonly raw_unit?: string;
  readonly column?: string;
  readonly image_index: number;
  readonly needs_confirmation: true;
}

export interface LabelResponse {
  readonly schema_version: 1;
  readonly purpose: typeof labelPurpose;
  readonly request_id: string;
  readonly response_locale: BilProductionLocaleTag;
  readonly fields: readonly PrintedLabelReading[];
}

export class LabelInputFailure extends Error {
  constructor(readonly code: string, readonly status: 400 | 413 | 415) {
    super(code);
  }
}

function invalid(): never {
  throw new LabelInputFailure("invalid_label_request", 400);
}

function tooLarge(): never {
  throw new LabelInputFailure("label_image_too_large", 413);
}

function object(value: unknown): value is LabelJson {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

function exactObject(
  value: unknown,
  keys: readonly string[],
): value is LabelJson {
  return object(value) && Object.keys(value).length === keys.length &&
    keys.every((key) => Object.hasOwn(value, key));
}

async function readBoundedJson(
  request: Request,
  signal: AbortSignal,
): Promise<unknown> {
  const type = request.headers.get("content-type")?.split(";")[0].trim()
    .toLowerCase();
  if (type !== "application/json" || request.body === null) {
    throw new LabelInputFailure("unsupported_label_media_type", 415);
  }
  const declared = request.headers.get("content-length");
  if (declared !== null) {
    if (!/^\d+$/.test(declared)) invalid();
    if (Number(declared) > maxLabelRequestBytes) tooLarge();
  }
  const reader = request.body.getReader();
  const cancel = () => void reader.cancel().catch(() => {});
  signal.addEventListener("abort", cancel, { once: true });
  const decoder = new TextDecoder("utf-8", { fatal: true });
  let text = "";
  let bytes = 0;
  try {
    signal.throwIfAborted();
    while (true) {
      const { done, value } = await reader.read();
      signal.throwIfAborted();
      if (done) break;
      bytes += value.byteLength;
      if (bytes > maxLabelRequestBytes) {
        cancel();
        tooLarge();
      }
      text += decoder.decode(value, { stream: true });
    }
    return JSON.parse(text + decoder.decode());
  } catch (error) {
    signal.throwIfAborted();
    if (error instanceof LabelInputFailure) throw error;
    return invalid();
  } finally {
    signal.removeEventListener("abort", cancel);
    reader.releaseLock();
  }
}

function matchesMime(raw: Uint8Array, mime: LabelMime): boolean {
  switch (mime) {
    case "image/jpeg":
      return raw[0] === 255 && raw[1] === 216 && raw[2] === 255;
    case "image/png":
      return [137, 80, 78, 71, 13, 10, 26, 10].every((byte, i) =>
        raw[i] === byte
      );
    case "image/webp":
      return [82, 73, 70, 70].every((byte, i) => raw[i] === byte) &&
        [87, 69, 66, 80].every((byte, i) => raw[i + 8] === byte);
  }
}

async function hash(bytes: Uint8Array<ArrayBuffer>): Promise<string> {
  const digest = await crypto.subtle.digest("SHA-256", bytes);
  return Array.from(
    new Uint8Array(digest),
    (byte) => byte.toString(16).padStart(2, "0"),
  ).join("");
}

async function validateImage(value: unknown): Promise<LabelImage> {
  if (!exactObject(value, ["mime_type", "image_base64", "image_sha256"])) {
    invalid();
  }
  const { mime_type, image_base64, image_sha256 } = value;
  if (
    mime_type !== "image/jpeg" && mime_type !== "image/png" &&
    mime_type !== "image/webp"
  ) {
    invalid();
  }
  if (
    typeof image_base64 !== "string" ||
    typeof image_sha256 !== "string" || !sha256.test(image_sha256)
  ) invalid();
  if (image_base64.length > 4 * Math.ceil(maxLabelImageBytes / 3)) tooLarge();
  if (image_base64.length % 4 !== 0 || !base64.test(image_base64)) invalid();
  const padding = image_base64.endsWith("==")
    ? 2
    : image_base64.endsWith("=")
    ? 1
    : 0;
  if (image_base64.length / 4 * 3 - padding > maxLabelImageBytes) tooLarge();
  const decoded = atob(image_base64);
  const bytes = new Uint8Array(decoded.length);
  for (let i = 0; i < decoded.length; i++) bytes[i] = decoded.charCodeAt(i);
  if (!matchesMime(bytes, mime_type) || await hash(bytes) !== image_sha256) {
    invalid();
  }
  return { mime_type, image_base64, image_sha256 };
}

export async function parseLabelInput(
  request: Request,
  signal: AbortSignal,
): Promise<LabelInput> {
  const headerId = request.headers.get("x-idempotency-key");
  const value = await readBoundedJson(request, signal);
  if (
    !exactObject(value, [
      "schema_version",
      "purpose",
      "request_id",
      "requested_locale",
      "images",
      "_integrity",
    ])
  ) invalid();
  if (
    value.schema_version !== 1 || value.purpose !== labelPurpose ||
    typeof value.request_id !== "string" ||
    !requestKey.test(value.request_id) ||
    value.request_id !== headerId ||
    typeof value.requested_locale !== "string" ||
    value.requested_locale.length > 35 ||
    !Array.isArray(value.images) || value.images.length < 1 ||
    value.images.length > 2 ||
    !exactObject(value._integrity, ["grant_id"]) ||
    typeof value._integrity.grant_id !== "string" ||
    !grantId.test(value._integrity.grant_id)
  ) {
    invalid();
  }
  const images: LabelImage[] = [];
  for (const image of value.images) {
    signal.throwIfAborted();
    images.push(await validateImage(image));
  }
  signal.throwIfAborted();
  return {
    requestId: value.request_id,
    locale: resolveBilLocale(value.requested_locale),
    images,
    // Preserve the client's original attested payload, including locale input.
    integrityBody: value,
  };
}

export function labelLedgerRequestId(requestId: string): string {
  // The legacy meal-photo client and handler do not accept a colon in an ID.
  return `nutrition-label:${requestId}`;
}

export async function labelPayloadDigest(input: LabelInput): Promise<string> {
  return await hash(
    new TextEncoder().encode(JSON.stringify([
      labelPurpose,
      1,
      input.locale,
      input.images.map((image) => [image.mime_type, image.image_sha256]),
    ])),
  );
}

function printedText(value: unknown, max: number): string | null {
  if (typeof value !== "string" || value.length > max) return null;
  const text = value.trim();
  if (
    !text || Array.from(text).some((c) => {
      const code = c.charCodeAt(0);
      return code < 32 || code === 127;
    })
  ) return null;
  return text;
}

export function normalizeLabelReadings(
  value: unknown,
  imageCount: number,
): PrintedLabelReading[] | null {
  if (!Array.isArray(value) || value.length > 120) return null;
  const fields: PrintedLabelReading[] = [];
  for (const entry of value) {
    if (
      !object(entry) || typeof entry.field !== "string" ||
      !fieldSet.has(entry.field) ||
      typeof entry.image_index !== "number" ||
      !Number.isInteger(entry.image_index) ||
      entry.image_index < 0 || entry.image_index >= imageCount
    ) continue;
    const raw = printedText(entry.raw_text, 160);
    if (!raw) continue;
    const unit = printedText(entry.raw_unit, 24);
    const column = entry.column == null ? null : printedText(entry.column, 80);
    // Dropping a malformed column could falsely turn a multi-column label
    // into a single-column one. Keep supplied provenance valid or fail.
    if (entry.column != null && !column) return null;
    fields.push({
      field: entry.field as PrintedLabelField,
      raw_text: raw,
      ...(unit ? { raw_unit: unit } : {}),
      ...(column ? { column } : {}),
      image_index: entry.image_index,
      // Model confidence is not a calibrated OCR probability.
      needs_confirmation: true,
    });
  }
  return fields;
}

export function labelResponse(
  input: LabelInput,
  fields: readonly PrintedLabelReading[],
): LabelResponse {
  return {
    schema_version: 1,
    purpose: labelPurpose,
    request_id: input.requestId,
    response_locale: input.locale,
    fields,
  };
}

export function labelReplay(
  value: unknown,
  input: LabelInput,
): LabelResponse | null {
  if (
    !object(value) || value.schema_version !== 1 ||
    value.purpose !== labelPurpose ||
    value.request_id !== input.requestId ||
    value.response_locale !== input.locale
  ) return null;
  const fields = normalizeLabelReadings(value.fields, input.images.length);
  return fields?.length ? labelResponse(input, fields) : null;
}
