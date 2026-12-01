module Projects
  # Epic #1014 — les champs propres au design d'un projet : la surface du terrain
  # (page de l'outil « Conception »), la prochaine étape et la date d'arrivée
  # (écrans Demandes / Projets de la lentille, éditables en place).
  #
  # Ils s'écrivaient sur `Conceptio::DesignsController#update`, derrière le grant.
  # Garde désormais : appartenance au projet (ISC-844). Le `return_to` ramène le
  # triage à sa liste.
  #
  # #1059 (ISC-950) — LA PROCHAINE ÉTAPE EST UN GESTE DE COORDINATION. Décision de
  # Michael : en réunion, on note la décision sur le chantier qu'on regarde, sans
  # en être membre. Un porteur du grant non-membre écrit donc `design_next_step`
  # — et RIEN d'autre de ce formulaire : la surface du terrain et la date
  # d'arrivée sont des faits du chantier, pas des décisions de réunion. Le refus
  # est explicite plutôt que silencieux : un `permit` qui laisse tomber la clé
  # rendrait un 303 satisfait sur une écriture ignorée.
  class DesignsController < DesignBaseController
    def update
      return unless ensure_coordination_editor!(@design.id)
      return unless ensure_champs_autorises!

      if @design.update(params.require(:project).permit(*champs_autorises))
        redirect_to return_location(@design), status: :see_other
      else
        # Le montant du devis (2026-10-24) se saisit en texte libre : son erreur
        # rouvre le formulaire du Reporting ; toute autre est dite telle quelle.
        flash = if (@design.errors.attribute_names & %i[design_quote_euros design_quote_cents]).any?
          { design_quote_error: t("financio.reporting.money.manual_invalid") }
        else
          { alert: @design.errors.full_messages.to_sentence }
        end
        redirect_to return_location(@design), status: :see_other, flash: flash
      end
    end

    private

    # #1159 — la liste vit dans `ConceptionWriteAccess`, partagée avec l'API :
    # deux portes, un seul jeu de champs.
    def champs_autorises = ConceptionWriteAccess.writable_fields(coordination_only?(@design.id))

    def ensure_champs_autorises!
      refuses = params.require(:project).keys - champs_autorises
      return true if refuses.empty?

      refuser_ecriture!("conceptio.editor.roles.coordination_read_only")
    end
  end
end
