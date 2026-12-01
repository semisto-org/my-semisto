# ISC-1135 (#1181) — base des écrans du Terranova Builder.
#
# Même régime que Planto : la LECTURE est ouverte à tout User connecté, donc on
# neutralise la garde de grant héritée d'`InterfaceController`. Ce que gouverne
# le grant `builder`, ce sont les pouvoirs de TRAITEMENT — statuts, tags,
# fusion, notes internes — qui arrivent avec B3/B4 ; `require_builder_grant!`
# existe dès maintenant pour qu'ils s'y branchent sans réinventer la porte.
class Builder::BaseController < InterfaceController
  self.interface_key = "builder"

  before_action :require_hub

  private

  # Lecture ouverte : `require_authentication` suffit. On ne réclame PAS de grant
  # pour déposer une demande — c'est tout le propos d'un gestionnaire d'évolution
  # COLLABORATIF.
  def guard_interface_access
    Current.interface = self.class.interface_key
  end

  # Les gestes de bâtisseur (B3/B4). Sans grant → retour lecture seule.
  def require_builder_grant!
    return if can_build?

    respond_to do |format|
      format.turbo_stream { head :forbidden }
      format.html { redirect_to builder_root_path, alert: t("flash.tenancy.interface_denied") }
    end
  end

  def can_build? = !!Current.user&.builder?
  helper_method :can_build?

  # Le bucket de TOUTES les demandes — composé au besoin. C'est le seul endroit
  # de la lentille qui le connaît.
  def builder_project
    @builder_project ||= Project.builder
  end
  helper_method :builder_project
end
