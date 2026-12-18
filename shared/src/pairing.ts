import { z } from "zod";
import { deviceNameSchema } from "./devices.ts";

// Без схожих символів: 0 і O, 1, I та L.
export const CODE_ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789";
export const CODE_LENGTH = 8;

export const pairingStartSchema = z.strictObject({
  name: deviceNameSchema,
  platform: z.enum(["windows", "linux", "android", "web"]),
});

export const pairingCodeSchema = z.strictObject({
  code: z
    .string()
    .max(20)
    // Людина може ввести «k7mp-4xrd» або «K7MP 4XRD».
    .transform((text) => text.toUpperCase().replace(/[\s-]/g, ""))
    .pipe(z.string().regex(new RegExp(`^[${CODE_ALPHABET}]{${CODE_LENGTH}}$`))),
});

export const pairingClaimSchema = z.strictObject({
  secret: z.string().min(1).max(100),
});

export type Platform = z.infer<typeof pairingStartSchema>["platform"];
