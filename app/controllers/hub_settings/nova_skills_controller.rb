module HubSettings
  # ISC-618/835 (#997) — les SAVOIRS de Nova écrits dans Terranova, édités là où
  # se règle déjà le reste de Nova. Un seul écran pour deux emplois du même
  # objet : le savoir ordinaire (collé au prompt système, ISC-618) et le
  # GABARIT DE COMPTE RENDU (D4 — un par hub, un par type de réunion qui prime).
  #
  # C'est de la configuration d'assistant, pas une ressource métier : elle
  # n'est pas au registre de l'API, mais la parité interface ↔ API (MCP,
  # 2026-10-05) lui a donné son miroir, aux mêmes gardes —
  # `Api::V1::HubSettings::NovaSkillsController`.
  #
  # Portée hub, toujours : `current_hub.nova_skills` en écriture comme en
  # lecture. Les savoirs GLOBAUX (hub_id nul, hérités par tous les hubs) se
  # LISENT ici mais ne s'éditent pas — ils ne sont pas à ce hub.
  class NovaSkillsController < BaseController
    before_action :set_skill, only: %i[edit update destroy toggle approve]

    # La liste, l'ajout et la modification (corps avec pièces jointes compris) sont en React
    # (`/app/hub/settings/nova`) et l'écran React ne renvoie plus ici : `index`, `new` et `edit` y redirigent. `?ancienne=1`
    # garde les deux formulaires v1 servis : le banc système `hub_settings_nova_knowledge_test` y prouve l'éditeur Lexxy
    # partagé de la v1.
    def index
      redirects_to_react
    end

    def new
      return if params[:ancienne].blank? && redirects_to_react

      @skill = current_hub.nova_skills.new(kind: params[:kind].presence_in(NovaSkill::KINDS) || NovaSkill::KNOWLEDGE)
    end

    def create
      @skill = current_hub.nova_skills.new(skill_params)
      return render :new, status: :unprocessable_content unless @skill.save

      redirect_to hub_settings_nova_skills_path, notice: t("flash.nova_skills.ajoute")
    end

    def edit
      redirects_to_react if params[:ancienne].blank?
    end

    def update
      return render :edit, status: :unprocessable_content unless @skill.update(skill_params)

      redirect_to hub_settings_nova_skills_path, notice: t("flash.nova_skills.enregistre")
    end

    def destroy
      @skill.destroy!
      redirect_to hub_settings_nova_skills_path, notice: t("flash.nova_skills.retire")
    end

    # ISC-620 — COUPER un savoir sans le perdre. Un tarif qui ne vaut plus pour
    # la saison n'est pas une erreur à supprimer : on l'éteint, il sort du
    # prompt de Nova (scope `enabled`), et il revient d'un clic l'an prochain.
    # Bascule d'ÉTAT, jamais une valeur postée : le seul geste que l'écran
    # offre est « l'inverse d'aujourd'hui », et rien à forger.
    def toggle
      @skill.update!(enabled: !@skill.enabled)
      redirect_to hub_settings_nova_skills_path,
        notice: t(@skill.enabled ? "flash.nova_skills.active" : "flash.nova_skills.coupe")
    end

    # Mémoire d'équipe — VALIDER un savoir que Nova a proposé : il devient un
    # savoir ordinaire, actif dès le message suivant. Refuser, c'est `destroy`.
    def approve
      @skill.mark_valid!
      redirect_to hub_settings_nova_skills_path, notice: t("flash.nova_skills.valide")
    end

    private

    # Scopé au hub COURANT : un id d'un autre hub ne se trouve pas ici, et
    # l'isolation ne se délègue pas à la liste que l'écran a bien voulu rendre.
    def set_skill = @skill = current_hub.nova_skills.find(params[:id])

    # `meeting_type_id` vide → nil : c'est le gabarit PAR DÉFAUT du hub, et une
    # chaîne vide n'est pas un type.
    def skill_params
      params.require(:nova_skill)
            .permit(:title, :usage, :kind, :meeting_type_id, :enabled, :body)
            .tap { |p| p[:meeting_type_id] = p[:meeting_type_id].presence }
    end
  end
end
