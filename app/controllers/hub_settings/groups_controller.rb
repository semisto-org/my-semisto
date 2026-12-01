module HubSettings
  # #874 — les groupes d'utilisateurs, déplacés d'Adminland vers les Paramètres
  # du hub. Le déplacement n'est pas une réparation de modèle : `Group` porte
  # déjà `belongs_to :hub`, `scope_regime :hub` (ISC-204) et une unicité
  # `[hub_id, name]`. C'est l'ÉCRAN qui vivait au mauvais endroit — un écran
  # mono-hub dans l'admin réseau (décision Michael du 2026-08-24, cf. #875).
  #
  # Trois défauts fonctionnels voyagent avec le déplacement :
  #   • le formulaire d'ajout n'avait AUCUN bouton de soumission — le geste
  #     était littéralement impossible ;
  #   • pas d'action `update` : renommer un groupe imposait de le supprimer,
  #     donc de perdre ses membres ;
  #   • l'ajout était unitaire là où Michael veut un lot.
  class GroupsController < BaseController
    def index
      @groups = current_hub.groups.order(:name).includes(:users)
      @candidats_par_groupe = @groups.to_h { |g| [ g.id, candidats_pour(g) ] }
    end

    def create
      current_hub.groups.create!(name: group_params[:name])
      redirect_to hub_settings_groups_path, notice: t("flash.groups.created")
    rescue ActiveRecord::RecordInvalid => e
      redirect_to hub_settings_groups_path, alert: e.record.errors.full_messages.to_sentence
    end

    # Renommer sans rien perdre : `GroupMembership` pointe l'id, pas le nom, et
    # `Group#handle` dérive du nom — la poignée de mention suit donc le nouveau
    # nom sans qu'on ait rien à recalculer.
    def update
      groupe = current_hub.groups.find(params[:id])
      groupe.update!(group_params)
      redirect_to hub_settings_groups_path, notice: t("flash.groups.renamed")
    rescue ActiveRecord::RecordInvalid => e
      redirect_to hub_settings_groups_path, alert: e.record.errors.full_messages.to_sentence
    end

    # #1021 — la suppression peut être REFUSÉE : supprimer un groupe délie tous
    # ses projets d'un coup, et le garde du dernier humain vaut aussi là. On
    # rend le refus du modèle plutôt qu'un « Groupe supprimé » qui mentirait.
    def destroy
      groupe = current_hub.groups.find(params[:id])
      if groupe.destroy
        redirect_to hub_settings_groups_path, notice: t("flash.groups.deleted")
      else
        redirect_to hub_settings_groups_path, alert: groupe.errors.full_messages.to_sentence
      end
    end

    # UN LOT, pas une personne. La recherche part de `current_hub.users` : un id
    # d'un autre hub ne ressort tout simplement pas, et c'est l'isolation qui le
    # dit — pas une garde ajoutée à côté.
    #
    # Et surtout : PAS de tout-ou-rien. Un id inconnu dans un lot de cinq ne doit
    # pas faire perdre les quatre autres — on ajoute ce qui est ajoutable et on
    # NOMME ce qui ne l'était pas. `find_or_create_by!` rend le geste idempotent :
    # réajouter quelqu'un déjà membre ne double rien et ne lève rien. Le lot vit
    # au modèle (`Group#ajouter_membres!`), que l'API appelle aussi.
    def add_members
      groupe = current_hub.groups.find(params[:id])
      lot = groupe.ajouter_membres!(params[:user_ids])

      redirect_to hub_settings_groups_path, **message_de_lot(lot.trouves, lot.inconnus, lot.demandes)
    end

    # #1021 (ISC-861) — sortir quelqu'un du groupe lui ferme les projets où il
    # n'était là QUE par lui. Aucune ligne à écrire ici : la réconciliation vit
    # dans `GroupMembership` (elle vaut donc aussi pour l'API et l'import).
    #
    # `project_id` rend simplement la main à l'écran d'où l'on vient (le geste
    # est offert depuis les Personnes d'un projet, #1021 ISC-862) : il est résolu
    # DANS le hub courant, jamais suivi tel quel — pas de redirection ouverte.
    def remove_member
      groupe = current_hub.groups.find(params[:id])
      lien = groupe.group_memberships.find_by(user_id: params[:user_id])
      return redirect_to(retour_apres_retrait, notice: t("flash.groups.member_removed")) if lien.nil?

      # Le refus vient du MODÈLE (`GroupMembership`) — sortir quelqu'un ne peut
      # pas vider un projet lié de tout membre humain. Ici on le TRADUIT, avec
      # le nom du projet en cause : le contrôleur ne rejoue pas la règle.
      if lien.destroy
        redirect_to retour_apres_retrait, notice: t("flash.groups.member_removed")
      else
        redirect_to retour_apres_retrait, alert: lien.errors.full_messages.to_sentence
      end
    end

    private

    def retour_apres_retrait
      projet = params[:project_id].present? && current_hub.projects.find_by(id: params[:project_id])
      projet ? project_people_path(projet) : hub_settings_groups_path
    end

    def group_params = params.require(:group).permit(:name)

    # Les candidats d'un groupe : les membres du hub qui n'y sont pas encore.
    # La requête part de `current_hub` — aucune personne d'un autre hub ne peut
    # apparaître dans la liste, donc aucune ne peut être proposée au choix.
    def candidats_pour(groupe)
      current_hub.users.where.not(id: groupe.user_ids).par_nom
    end

    def message_de_lot(trouves, inconnus, demandes)
      return { alert: t("flash.groups.members_none") } if demandes.empty?
      return { alert: t("flash.groups.members_all_unknown") } if trouves.empty?
      if inconnus.any?
        return { alert: t("flash.groups.members_partial", count: trouves.size, ids: inconnus.to_sentence) }
      end

      { notice: t("flash.groups.members_added", count: trouves.size) }
    end
  end
end
