import { useState } from "react";
import { seDeconnecter } from "../api/memberProfile";

// Leaving a member session (portal door, no team account): the portal API
// closes the session, then the browser follows its exit (the login page).
// `refus` stays true until the next try, for the shell to say it.
export function useSeDeconnecterDuPortail() {
  const [envoi, setEnvoi] = useState(false);
  const [refus, setRefus] = useState(false);
  const partir = async () => {
    if (envoi) return;
    setEnvoi(true);
    setRefus(false);
    try {
      const { redirect } = await seDeconnecter();
      window.location.assign(redirect);
    } catch {
      setEnvoi(false);
      setRefus(true);
    }
  };
  return { partir: () => void partir(), envoi, refus };
}
