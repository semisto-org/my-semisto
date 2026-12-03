module Api
  module V1
    module HubSettings
      # 2026-10-23 — LES CARNETS par l'API, miroir de `::HubSettings::CarnetsController`.
      # Même garde (admins du hub), même porte d'écriture (`Carnet#apply`) :
      # `pdf` est le `signed_id` d'un envoi direct (`POST /direct_uploads`),
      # `author_ids` la liste ORDONNÉE des membres auteurs (elle remplace),
      # `published` met en ligne (true) ou remet en brouillon (false),
      # `description` est du HTML (texte riche). Les lectures dans la liseuse :
      # `reads`, `readers_count`, `last_read_at` ; `GET /{id}` détaille `readers`.
      class CarnetsController < BaseController
        FIELDS = %i[title description pdf published].freeze

        def index
          carnets = current_hub.carnets.recent_first.includes(:authors, :rich_text_description).with_attached_pdf.to_a
          stats = Carnet.read_stats(carnets)
          render json: { carnets: carnets.map { carnet_json(_1, stats: stats[_1.id]) } }
        end

        def show
          carnet = find_carnet
          render json: { carnet: carnet_json(carnet, stats: Carnet.read_stats([ carnet ])[carnet.id])
                                   .merge(readers: carnet.readers_summary) }
        end

        def create
          save_and_render(current_hub.carnets.new(created_by: Current.user), :created)
        end

        def update
          save_and_render(find_carnet, :ok)
        end

        def destroy
          find_carnet.destroy!
          head :no_content
        end

        # A proposal without its formatted PDF is refused by the model (v1 says
        # so in a flash): 422 `invalid` with its messages, never a 500.
        def publish
          carnet = find_carnet
          carnet.publish!
          render json: { carnet: carnet_json(carnet) }
        rescue ActiveRecord::RecordInvalid
          render_error("invalid", :unprocessable_content, messages: carnet.errors.full_messages)
        end

        def unpublish
          carnet = find_carnet
          carnet.unpublish!
          render json: { carnet: carnet_json(carnet) }
        end

        def decline
          carnet = find_carnet
          carnet.decline!(params[:decline_note] || params.dig(:carnet, :decline_note))
          render json: { carnet: carnet_json(carnet) }
        rescue Carnet::Editorial::StepRefused
          render_error("wrong_stage", :unprocessable_content)
        end

        # Le circuit éditorial : `step` ∈ approve_topic, request_changes,
        # approve_manuscript (avec `note`), publish_design (avec `pdf`).
        STEPS = %w[approve_topic request_changes approve_manuscript publish_design].freeze

        def step
          carnet = find_carnet
          step = params[:step].to_s
          return render_error("unknown_step", :unprocessable_content) unless STEPS.include?(step)

          step == "publish_design" ? carnet.publish_design!(uploaded_pdf(params[:pdf])) : carnet.public_send(:"#{step}!", params[:note])
          render json: { carnet: carnet_json(carnet.reload) }
        rescue Carnet::Editorial::StepRefused
          render_error("wrong_stage", :unprocessable_content)
        rescue ActiveRecord::RecordInvalid
          render_error("invalid", :unprocessable_content, messages: carnet.errors.full_messages)
        rescue ApiDirectUpload::Refused => e
          render_error(e.code, :unprocessable_content, field: "pdf")
        end

        private

        # The PDF is the `signed_id` of a direct upload reserved by ME for THIS
        # hub (`ApiDirectUpload.blob_for!`): a blob signed for someone else, or
        # for another hub, is refused (422 `invalid_signed_id`), never attached.
        def uploaded_pdf(signed_id)
          signed_id.present? ? ApiDirectUpload.blob_for!(signed_id, user: Current.user, hub: current_hub) : nil
        end

        def find_carnet = current_hub.carnets.find(params[:id])

        def save_and_render(carnet, status)
          fields = attrs(:carnet, *FIELDS)
          author_ids = params.key?(:author_ids) ? Array(params[:author_ids]) : params.dig(:carnet, :author_ids)&.then { Array(_1) }
          publish = fields.key?(:published) ? boolean(fields[:published]) : nil
          pdf = uploaded_pdf(fields[:pdf])
          if carnet.apply(fields.slice(*Carnet::EDITABLE_ATTRIBUTES), pdf: pdf, author_ids: author_ids, publish: publish)
            render json: { carnet: carnet_json(carnet.reload) }, status: status
          else
            render_error("invalid", :unprocessable_content, messages: carnet.errors.full_messages, fields: carnet.errors.attribute_names)
          end
        rescue ApiDirectUpload::Refused => e
          render_error(e.code, :unprocessable_content, field: "pdf")
        end

        def carnet_json(carnet, stats: nil)
          { id: carnet.id, title: carnet.title, description: carnet.description&.body&.to_html.to_s,
            published: carnet.published?, published_at: carnet.published_at,
            proposed_by: carnet.proposed_by && { id: carnet.proposed_by.id, name: carnet.proposed_by.display_name },
            stage: carnet.stage, stage_changed_at: carnet.stage_changed_at, review_note: carnet.review_note,
            manuscript: carnet.manuscript.attached? ? FileDownload.payload(carnet.manuscript.blob) : nil,
            manuscript_version: carnet.manuscript_version,
            declined_at: carnet.declined_at, decline_note: carnet.decline_note,
            authors: carnet.authors.map { |m| { id: m.id, name: m.display_name } },
            pdf: carnet.pdf.attached? ? FileDownload.payload(carnet.pdf.blob) : nil,
            reads: stats&.fetch(:opens) || 0, readers_count: stats&.fetch(:readers) || 0,
            last_read_at: stats&.fetch(:last_read_at), thanks: carnet.thanks.size,
            created_at: carnet.created_at, updated_at: carnet.updated_at }
        end
      end
    end
  end
end
