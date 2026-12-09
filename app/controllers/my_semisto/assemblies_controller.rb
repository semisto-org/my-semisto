module MySemisto
  # Fiche détaillée d'une Assemblée Générale côté membre (Epic #355, 2026-07-23) :
  # date, titre, notes et documents (PV, comptes, convocation) téléchargeables.
  #
  # ACCÈS : réservé aux membres EFFECTIFS pour la période de cette AG. On ne peut
  # voir une AG que si l'on est (ou a été) effectif d'un hub à la date où elle s'est
  # tenue — sinon 404 opaque (jamais joignable par URL directe, même règle que les
  # fiches annuaire opt-out). Un adhérent ne voit aucune AG.
  class AssembliesController < BaseController
    before_action :require_asbl_member!
    def show
      @assembly = accessible_assembly(params[:id])
      return head :not_found if @assembly.nil?

      redirige_vers_react(id: @assembly.id)
    end

    private

    def accessible_assembly(id)
      current_member.member_enrollments.associatives.includes(:hub, :membership_type_changes).each do |enrollment|
        assembly = enrollment.hub.general_assemblies.with_attached_documents.find_by(id: id)
        return assembly if assembly && enrollment.effectif_on?(assembly.held_on)
      end
      nil
    end
  end
end
