import { getApp } from "firebase-admin/app";
import { getDatabase, getDatabaseWithUrl } from "firebase-admin/database";
/** Keep Functions, seed and clients on the same explicit RTDB instance. */
export function transportRealtime() {
  if (process.env.FIREBASE_DATABASE_EMULATOR_HOST) {
    if (process.env.GCLOUD_PROJECT !== "demo-stopiq")
      throw Error("Local transport functions require demo-stopiq");
    if (getApp().options.databaseURL?.includes("demo-stopiq-default-rtdb"))
      return getDatabase();
    return getDatabaseWithUrl(
      "https://demo-stopiq-default-rtdb.firebaseio.com",
    );
  }
  return process.env.STOPIQ_DATABASE_URL
    ? getDatabaseWithUrl(process.env.STOPIQ_DATABASE_URL)
    : getDatabase();
}
