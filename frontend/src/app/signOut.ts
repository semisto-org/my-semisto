import { useState } from "react";
import { disconnectSelf } from "../api/memberProfile";

// Leaving a member session (portal door, no team account): the portal API
// closes the session, then the browser follows its exit (the login page).
// `refus` stays true until the next try, for the shell to say it.
export function usePortalDisconnectSelf() {
  const [sending, setSending] = useState(false);
  const [refusal, setRefusal] = useState(false);
  const leave = async () => {
    if (sending) return;
    setSending(true);
    setRefusal(false);
    try {
      const { redirect } = await disconnectSelf();
      window.location.assign(redirect);
    } catch {
      setSending(false);
      setRefusal(true);
    }
  };
  return { leave: () => void leave(), sending: sending, refusal: refusal };
}
