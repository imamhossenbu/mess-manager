"use client";

import { motion, MotionConfig } from "motion/react";

// A template re-mounts on every navigation, so each page slides in softly.
// MotionConfig honours the system "reduce motion" setting.
export default function PanelTemplate({ children }: { children: React.ReactNode }) {
  return (
    <MotionConfig reducedMotion="user">
      <motion.div
        initial={{ opacity: 0, y: 10 }}
        animate={{ opacity: 1, y: 0 }}
        transition={{ duration: 0.32, ease: [0.22, 1, 0.36, 1] }}
      >
        {children}
      </motion.div>
    </MotionConfig>
  );
}
