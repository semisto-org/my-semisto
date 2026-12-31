module Api
  module V1
    module Network
      # ISC-621 (#778) : les SAVOIRS GLOBAUX de Nova et ses dépôts GitHub
      # globaux (`hub_id` NULL), hérités par tous les hubs. L'écran est dans
      # l'app (`/app/network/nova`), réservé aux superadmins.
      #
      #   GET    /network/nova_skills      → savoirs et dépôts du réseau
      #   POST   /network/nova_skills      → ajoute un savoir global
      #   PATCH  /network/nova_skills/:id  → le modifie (titre, usage, actif, corps)
      #   DELETE /network/nova_skills/:id  → le retire de tous les hubs
      #
      # Tout est un geste d'ÉCRAN (`require_screen!`), la lecture comprise : ce qu'on
      # écrit ici part dans chaque conversation de Nova, dans tous les hubs ; aucun
      # jeton ne le lit ni ne l'écrit (la v1 le disait déjà : « écran et pas API »).
      #
      # L'isolation tient dans les deux sens, comme en v1 : `hub_id` et `kind`
      # sont forcés (jamais lus des paramètres), et tout se cherche dans les
      # lignes globales, si bien qu'un savoir de hub est un 404 ici.
      class NovaSkillsController < BaseController
        # Lire aussi est un geste d'écran : ce que le réseau dit à Nova (corps des
        # savoirs, dépôts) ne sort pas par un jeton.
        before_action :require_screen!
        before_action :set_skill, only: %i[update destroy]

        def index
          render json: { network_nova: {
            skills: global.includes(:rich_text_body).order(:title).map { |s| skill_json(s) },
            repos: NovaSkillRepo.where(hub_id: nil).order(:created_at).map { |r| NovaSkillReposController.repo_json(r) },
            max_body: NovaSkill::MAX_BODY
          } }
        end

        def create
          skill = NovaSkill.create!(skill_params)
          render json: { nova_skill: skill_json(skill) }, status: :created
        rescue ApiDirectUpload::Refused => e
          render_error(e.code, :unprocessable_content, field: "body")
        end

        def update
          require_readable_body!("body_not_editable", "body", sent_body?, @skill.body)
          @skill.update!(skill_params(existants: RichBodyWithAttachments.sgids_of(@skill.body)))
          render json: { nova_skill: skill_json(@skill) }
        rescue ApiDirectUpload::Refused => e
          render_error(e.code, :unprocessable_content, field: "body")
        end

        def destroy
          @skill.destroy!
          head :no_content
        end

        private

        # Les savoirs globaux, et eux seuls (les gabarits de compte rendu sont
        # l'affaire d'UNE équipe : un gabarit global ne servirait jamais).
        def global = NovaSkill.where(hub_id: nil).knowledge

        def set_skill = @skill = global.find(params[:id])

        def skill_params(existants: [])
          fields = params.permit(:title, :usage, :enabled, :body)
          fields = fields.merge(params[:nova_skill].permit(:title, :usage, :enabled, :body)) if params[:nova_skill].respond_to?(:permit)
          # Le corps garde ses fichiers joints : gardés, neufs (envoi direct) ou retirés.
          fields[:body] = RichBodyWithAttachments.resolve(fields[:body].to_s, user: Current.user, hub: uploads_hub, existants: existants) if fields[:body].present?
          fields.merge(hub_id: nil, kind: NovaSkill::KNOWLEDGE)
        end

        # Le réseau saute `set_api_hub` : `Current.hub` est vide. Un fichier joint s'est
        # pourtant réservé (`/direct_uploads`) pour le hub de la session, celui du jeton
        # sans `X-Hub-Id` ; c'est le même ici, et seulement s'il est encore un rattachement.
        def uploads_hub
          hub_id = @current_api_token.hub_id
          hub_id && Current.user.memberships.find_by(hub_id: hub_id)&.hub
        end

        def sent_body? = params.key?(:body) || (params[:nova_skill].respond_to?(:key?) && params[:nova_skill].key?(:body))

        def skill_json(skill)
          body = skill.body&.body
          {
            id: skill.id,
            title: skill.title,
            usage: skill.usage.presence,
            enabled: skill.enabled,
            updated_on: skill.updated_at.to_date.iso8601,
            body_html: body ? ActionController::Base.helpers.sanitize(body.to_html) : "",
            # Le corps tel que l'éditeur le reprend, pièces jointes décrites. Nil quand il porte un
            # élément que l'éditeur ne sait pas garder : il se lit alors tel quel.
            body_source_html: (RichBodyWithAttachments.source_html(skill.body) if RichEditor.readable_back_with_attachments?(skill.body))
          }
        end
      end
    end
  end
end
