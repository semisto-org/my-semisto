module Network
  # ISC-621 (#778) — LES SAVOIRS GLOBAUX DE NOVA, l'étage du réseau.
  #
  # `NovaSkill` et `NovaSkillRepo` portent depuis ISC-34/618 un régime à deux
  # étages : `hub_id` renseigné = la configuration de CE hub, `hub_id` NULL = une
  # configuration du RÉSEAU, héritée par tous les hubs. L'étage global était
  # câblé au modèle (`for_hub` le lit en premier) et même affiché sur l'écran de
  # hub — mais aucun chemin de l'application ne permettait d'y écrire. Cet écran
  # est ce chemin, à sa place naturelle : `/network`, réservé aux superadmins.
  #
  # La garde d'accès n'est PAS écrite ici : `InterfaceController` refuse déjà la
  # zone « network » à quiconque n'est pas superadmin, sur tous les verbes
  # (`before_action :enter_interface`). Une garde recopiée est une garde qui
  # dérive.
  #
  # ── L'ISOLATION, DANS LES DEUX SENS ─────────────────────────────────────────
  # Cet écran ne voit et n'écrit QUE des lignes globales : `hub_id` est forcé à
  # NULL en écriture (jamais lu des paramètres) et toutes les lectures passent
  # par `globaux`. Un id de savoir appartenant à un hub ne se trouve donc pas
  # ici — un superadmin qui tenterait de l'éditer par cette porte prend un 404,
  # et l'écran du hub reste le seul endroit où le hub s'édite. Symétriquement,
  # rien de ce qu'un hub contient n'apparaît sur cette page.
  #
  # v2 : la liste, l'ajout et les dépôts vivent dans l'app (`/app/network/nova`,
  # API `Api::V1::Network::NovaSkillsController`, gestes d'écran seulement).
  # Le corps d'un savoir, pièces jointes comprises, s'édite dans l'app et l'écran React
  # ne renvoie plus ici : la page d'édition y redirige aussi, après la garde du réseau et la
  # recherche du savoir global. `?ancienne=1` la garde servie : c'est la dernière page v1 de la
  # lentille Réseau, celle que les sondes de lentilles mesurent (`frame_screens_test`). Restent
  # ici la mise à jour et le retrait v1.
  class NovaSkillsController < InterfaceController
    self.interface_key = "network"

    before_action :set_skill, only: %i[edit update destroy]

    def index
      redirect_to "/app/network/nova"
    end

    def new
      redirect_to "/app/network/nova"
    end

    def edit
      redirects_to_react if params[:ancienne].blank?
    end

    def update
      return render :edit, status: :unprocessable_content unless @skill.update(skill_params)

      redirect_to "/app/network/nova", notice: t("flash.nova_skills.enregistre")
    end

    def destroy
      @skill.destroy!
      redirect_to "/app/network/nova", notice: t("flash.nova_skills.retire")
    end

    private

    # Les SAVOIRS globaux, et eux seuls. Les gabarits de compte rendu en sont
    # exclus par construction : `NovaSkill.minutes_template_for` ne regarde que
    # les lignes du hub (un compte rendu est la forme qu'UNE équipe s'est
    # donnée), un gabarit global ne servirait donc jamais à rien.
    def global = NovaSkill.where(hub_id: nil).knowledge

    def set_skill = @skill = global.find(params[:id])

    # `hub_id` et `kind` ne viennent JAMAIS des paramètres : cet écran écrit du
    # savoir global, un point c'est tout. Les permettre laisserait cette porte
    # fabriquer une ligne de hub — exactement la fuite que l'isolation interdit.
    def skill_params
      params.require(:nova_skill)
            .permit(:title, :usage, :enabled, :body)
            .merge(hub_id: nil, kind: NovaSkill::KNOWLEDGE)
    end
  end
end
