module Api
  module V1
    module HubSettings
      # 2026-10-23 — LES CARNETS par l'API, miroir de `::HubSettings::NotebooksController`.
      # Même garde (admins du hub), même porte d'écriture (`Carnet#apply`) :
      # `pdf` est le `signed_id` d'un envoi direct (`POST /direct_uploads`),
      # `author_ids` la liste ORDONNÉE des membres auteurs (elle remplace),
      # `published` met en ligne (true) ou remet en brouillon (false),
      # `description` est du HTML (texte riche). Les lectures dans la liseuse :
      # `reads`, `readers_count`, `last_read_at` ; `GET /{id}` détaille `readers`.
      class NotebooksController < BaseController
        FIELDS = %i[title description pdf published].freeze

        def index
          notebooks = current_hub.notebooks.recent_first.includes(:authors, :rich_text_description).with_attached_pdf.to_a
          stats = Notebook.read_stats(notebooks)
          render json: { notebooks: notebooks.map { notebook_json(_1, stats: stats[_1.id]) } }
        end

        def show
          notebook = find_notebook
          render json: { notebook: notebook_json(notebook, stats: Notebook.read_stats([ notebook ])[notebook.id])
                                   .merge(readers: notebook.readers_summary) }
        end

        def create
          save_and_render(current_hub.notebooks.new(created_by: Current.user), :created)
        end

        def update
          save_and_render(find_notebook, :ok)
        end

        def destroy
          find_notebook.destroy!
          head :no_content
        end

        # A proposal without its formatted PDF is refused by the model (v1 says
        # so in a flash): 422 `invalid` with its messages, never a 500.
        def publish
          notebook = find_notebook
          notebook.publish!
          render json: { notebook: notebook_json(notebook) }
        rescue ActiveRecord::RecordInvalid
          render_error("invalid", :unprocessable_content, messages: notebook.errors.full_messages)
        end

        def unpublish
          notebook = find_notebook
          notebook.unpublish!
          render json: { notebook: notebook_json(notebook) }
        end

        def decline
          notebook = find_notebook
          notebook.decline!(params[:decline_note] || params.dig(:notebook, :decline_note))
          render json: { notebook: notebook_json(notebook) }
        rescue Notebook::Editorial::StepRefused
          render_error("wrong_stage", :unprocessable_content)
        end

        # Le circuit éditorial : `step` ∈ approve_topic, request_changes,
        # approve_manuscript (avec `note`), publish_design (avec `pdf`).
        STEPS = %w[approve_topic request_changes approve_manuscript publish_design].freeze

        def step
          notebook = find_notebook
          step = params[:step].to_s
          return render_error("unknown_step", :unprocessable_content) unless STEPS.include?(step)

          step == "publish_design" ? notebook.publish_design!(uploaded_pdf(params[:pdf])) : notebook.public_send(:"#{step}!", params[:note])
          render json: { notebook: notebook_json(notebook.reload) }
        rescue Notebook::Editorial::StepRefused
          render_error("wrong_stage", :unprocessable_content)
        rescue ActiveRecord::RecordInvalid
          render_error("invalid", :unprocessable_content, messages: notebook.errors.full_messages)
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

        def find_notebook = current_hub.notebooks.find(params[:id])

        def save_and_render(notebook, status)
          fields = attrs(:notebook, *FIELDS)
          author_ids = params.key?(:author_ids) ? Array(params[:author_ids]) : params.dig(:notebook, :author_ids)&.then { Array(_1) }
          publish = fields.key?(:published) ? boolean(fields[:published]) : nil
          pdf = uploaded_pdf(fields[:pdf])
          if notebook.apply(fields.slice(*Notebook::EDITABLE_ATTRIBUTES), pdf: pdf, author_ids: author_ids, publish: publish)
            render json: { notebook: notebook_json(notebook.reload) }, status: status
          else
            render_error("invalid", :unprocessable_content, messages: notebook.errors.full_messages, fields: notebook.errors.attribute_names)
          end
        rescue ApiDirectUpload::Refused => e
          render_error(e.code, :unprocessable_content, field: "pdf")
        end

        def notebook_json(notebook, stats: nil)
          { id: notebook.id, title: notebook.title, description: notebook.description&.body&.to_html.to_s,
            published: notebook.published?, published_at: notebook.published_at,
            proposed_by: notebook.proposed_by && { id: notebook.proposed_by.id, name: notebook.proposed_by.display_name },
            stage: notebook.stage, stage_changed_at: notebook.stage_changed_at, review_note: notebook.review_note,
            manuscript: notebook.manuscript.attached? ? FileDownload.payload(notebook.manuscript.blob) : nil,
            manuscript_version: notebook.manuscript_version,
            declined_at: notebook.declined_at, decline_note: notebook.decline_note,
            authors: notebook.authors.map { |m| { id: m.id, name: m.display_name } },
            pdf: notebook.pdf.attached? ? FileDownload.payload(notebook.pdf.blob) : nil,
            reads: stats&.fetch(:opens) || 0, readers_count: stats&.fetch(:readers) || 0,
            last_read_at: stats&.fetch(:last_read_at), thanks: notebook.thanks.size,
            created_at: notebook.created_at, updated_at: notebook.updated_at }
        end
      end
    end
  end
end
