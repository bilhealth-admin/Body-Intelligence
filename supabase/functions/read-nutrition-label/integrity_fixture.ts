import { labelIntegrityAction, labelPurpose } from "./contract.ts";

// A synthetic photo signature and one byte, shared by the issuer tests.
export const labelIntegrityFixtureBody = {
  schema_version: 1,
  purpose: labelPurpose,
  request_id: "label_integrity_0001",
  requested_locale: "ar",
  images: [{
    mime_type: "image/png",
    image_base64: "iVBORw0KGgoB",
    image_sha256:
      "275f1bcbbb585c71e3b2184304eccfa0e37de92022ca3b6f4e9c10df32318d85",
  }],
};

export const labelIntegrityFixtureAction = labelIntegrityAction;
export const labelIntegrityFixtureDigest =
  "f4def314467e5276906f11b556da2fbc8e707d18e528597a655a2f2e5b389fa9";
