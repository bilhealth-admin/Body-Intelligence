import { normalizeLabelReadings } from "./contract.ts";

function equal(a: unknown, b: unknown) {
  if (JSON.stringify(a) !== JSON.stringify(b)) {
    throw Error("label evidence changed");
  }
}

Deno.test("net-only and fiber do not synthesize total carbohydrate", () => {
  const fields = [
    {
      field: "net_carbohydrates",
      raw_text: "7",
      raw_unit: "g",
      image_index: 0,
      needs_confirmation: true,
    },
    {
      field: "fiber",
      raw_text: "3",
      raw_unit: "g",
      image_index: 0,
      needs_confirmation: true,
    },
  ];
  equal(normalizeLabelReadings(fields, 1), fields);
});

Deno.test("raw and cooked source columns remain independent sightings", () => {
  const fields = [
    {
      field: "preparation_state",
      raw_text: "raw",
      column: "Raw / 100 g",
      image_index: 0,
      needs_confirmation: true,
    },
    {
      field: "total_carbohydrates",
      raw_text: "10",
      raw_unit: "g",
      column: "Raw / 100 g",
      image_index: 0,
      needs_confirmation: true,
    },
    {
      field: "preparation_state",
      raw_text: "cooked",
      column: "Cooked / 100 g",
      image_index: 1,
      needs_confirmation: true,
    },
    {
      field: "total_carbohydrates",
      raw_text: "4",
      raw_unit: "g",
      column: "Cooked / 100 g",
      image_index: 1,
      needs_confirmation: true,
    },
  ];
  equal(normalizeLabelReadings(fields, 2), fields);
});

Deno.test("older generic carbohydrate has no invented preparation or confidence", () => {
  const fields = [
    {
      field: "carbohydrates",
      raw_text: "10",
      raw_unit: "g",
      image_index: 0,
      needs_confirmation: true,
    },
  ];
  equal(normalizeLabelReadings(fields, 1), fields);
});
