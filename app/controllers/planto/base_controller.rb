# Phase 7 — base des écrans Planto (catalogue botanique GLOBAL). Contrairement
# aux autres shells de la constellation, la LECTURE est OUVERTE à tout User
# connecté : on neutralise la garde de grant héritée d'InterfaceController. Seule
# l'ÉCRITURE (édition inline / batch des tableurs) exige le grant `planto`
# (global), vérifiée par `require_planto_grant!` dans les contrôleurs de grille.
class Planto::BaseController < InterfaceController
  self.interface_key = "planto"

  private

  # Lecture ouverte (Phase 7) : `require_authentication` (concern Authentication)
  # suffit ; on ne réclame PAS de grant pour naviguer/consulter.
  def guard_interface_access
    Current.interface = self.class.interface_key
  end

  # Édition réservée au grant planto (global). Sans grant → retour lecture seule.
  # Base gelée (`Plant::FreezeSwitch`, étape 8) → lecture seule pour tout le monde.
  def require_planto_grant!
    return if can_edit_planto?
    respond_to do |format|
      format.turbo_stream { head :forbidden }
      format.html { redirect_to planto_root_path, alert: t(Plant::FreezeSwitch.active? ? "planto.gel.refus" : "flash.tenancy.interface_denied") }
    end
  end

  def can_edit_planto?
    !Plant::FreezeSwitch.active? && !!Current.user&.granted?("planto")
  end
  helper_method :can_edit_planto?
end
