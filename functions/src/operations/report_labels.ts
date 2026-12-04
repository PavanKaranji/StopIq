/** Export headers are translated; identifiers and ISO timestamps remain stable values. */
export const reportLabels: Record<string, [string, string]> = {
  attendance: ["Daily boarding", "ದೈನಂದಿನ ಹತ್ತುವಿಕೆ"],
  student_history: ["Student history", "ವಿದ್ಯಾರ್ಥಿ ಇತಿಹಾಸ"],
  punctuality: ["Route punctuality", "ಮಾರ್ಗ ಸಮಯಪಾಲನೆ"],
  distance_duration: ["Distance and duration", "ದೂರ ಮತ್ತು ಅವಧಿ"],
  utilisation: ["Driver / vehicle utilisation", "ಚಾಲಕ / ವಾಹನ ಬಳಕೆ"],
  late_departure: ["Late departures", "ತಡವಾದ ನಿರ್ಗಮನಗಳು"],
  notifications: ["Notification delivery", "ಅಧಿಸೂಚನೆ ವಿತರಣೆ"],
  date: ["Date", "ದಿನಾಂಕ"],
  tripId: ["Trip ID", "ಪ್ರಯಾಣ ಗುರುತು"],
  routeId: ["Route ID", "ಮಾರ್ಗ ಗುರುತು"],
  driverId: ["Driver ID", "ಚಾಲಕ ಗುರುತು"],
  busId: ["Vehicle ID", "ವಾಹನ ಗುರುತು"],
  studentId: ["Student ID", "ವಿದ್ಯಾರ್ಥಿ ಗುರುತು"],
  name: ["Student name", "ವಿದ್ಯಾರ್ಥಿ ಹೆಸರು"],
  status: ["Status", "ಸ್ಥಿತಿ"],
  stopId: ["Stop ID", "ನಿಲ್ದಾಣ ಗುರುತು"],
  boardedAt: ["Boarded at", "ಹತ್ತಿದ ಸಮಯ"],
  deboardedAt: ["Dropped at", "ಇಳಿದ ಸಮಯ"],
  stop: ["Stop", "ನಿಲ್ದಾಣ"],
  scheduled: ["Scheduled time", "ನಿಗದಿತ ಸಮಯ"],
  actual: ["Actual time", "ನೈಜ ಸಮಯ"],
  state: ["Stop status", "ನಿಲ್ದಾಣ ಸ್ಥಿತಿ"],
  delayMinutes: ["Delay (min)", "ವಿಳಂಬ (ನಿಮಿ)"],
  distanceMeters: ["Distance (m)", "ದೂರ (ಮೀ)"],
  durationSeconds: ["Duration (s)", "ಅವಧಿ (ಸೆ)"],
  resource: ["Driver / vehicle", "ಚಾಲಕ / ವಾಹನ"],
  trips: ["Trips", "ಪ್ರಯಾಣಗಳು"],
  lateDepartureMinutes: ["Departure delay (min)", "ನಿರ್ಗಮನ ವಿಳಂಬ (ನಿಮಿ)"],
  accepted: ["FCM accepted", "FCM ಸ್ವೀಕರಿಸಿದೆ"],
  failed: ["Failed", "ವಿಫಲವಾಗಿದೆ"],
  events: ["Events", "ಘಟನೆಗಳು"],
  boarded: ["Boarded", "ಹತ್ತಿದ್ದಾರೆ"],
  deboarded: ["Dropped", "ಇಳಿದಿದ್ದಾರೆ"],
  pending: ["Pending", "ಬಾಕಿ ಇದೆ"],
  absent: ["Absent", "ಗೈರು"],
  arrived: ["Arrived", "ಬಂದಿದೆ"],
  skipped: ["Skipped", "ಬಿಟ್ಟುಹೋಗಿದೆ"],
  unrecorded: ["Unrecorded", "ದಾಖಲಾಗಿಲ್ಲ"],
};
export const reportLabel = (key: string, language: "en" | "kn") =>
  reportLabels[key]?.[language === "kn" ? 1 : 0] ?? key;
export const localizeRows = (
  rows: Record<string, unknown>[],
  language: "en" | "kn",
) =>
  rows.map((row) =>
    Object.fromEntries(
      Object.entries(row).map(([k, v]) => [
        reportLabel(k, language),
        (k === "status" || k === "state") && typeof v === "string"
          ? reportLabel(v, language)
          : v,
      ]),
    ),
  );
