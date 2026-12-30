import { Navigate, Outlet, useParams, useSearchParams } from "react-router";
import { ToastProvider } from "../../../ui/Feedback";
import { VENUES } from "./criteria";

// The venue screens share their messages: « Lieu enregistré » follows from the
// form to the sheet.
export function VenueSpace() {
  return (
    <ToastProvider>
      <Outlet />
    </ToastProvider>
  );
}

// The venues were also set under « Réglages »: links kept from there still work.
export function SettingsVenueRedirect() {
  const { id } = useParams();
  const [params] = useSearchParams();
  return <Navigate replace to={id ? `${VENUES}/${id}` : params.get("new") ? `${VENUES}/new` : VENUES} />;
}
