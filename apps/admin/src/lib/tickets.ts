import type { Tone } from "@/components/ui";

export type TicketStatus = "open" | "answered" | "closed";

export const ticketStatus: Record<TicketStatus, { text: string; tone: Tone }> = {
  open: { text: "উত্তরের অপেক্ষায়", tone: "amber" },
  answered: { text: "উত্তর দেওয়া হয়েছে", tone: "blue" },
  closed: { text: "বন্ধ", tone: "gray" },
};

export const ticketCategory: Record<string, string> = {
  accounts: "হিসাব নিয়ে",
  app: "App-এ সমস্যা",
  account: "Account",
  suggestion: "পরামর্শ",
};

/** #১০৪২ */
export const ticketNo = (n: number) => `#${n.toLocaleString("bn-BD", { useGrouping: false })}`;
