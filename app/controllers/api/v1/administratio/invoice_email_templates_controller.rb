module Api
  module V1
    module Administratio
      # Le message des factures envoyées par e-mail (2026-10-29) — mêmes gestes
      # que l'écran Administratif › Réglages › E-mails des factures : lire les
      # messages (et le texte par défaut), écrire celui d'une structure ou d'un
      # pôle, le supprimer pour revenir au message plus général.
      class InvoiceEmailTemplatesController < BaseController
        def index
          templates = current_hub.invoice_email_templates.includes(:rich_text_body).order(:structure_id, :pole_id)
          render json: {
            invoice_email_templates: templates.map { serialize(_1) },
            default: { subject: InvoiceEmailTemplate.default_subject, body: InvoiceEmailTemplate.default_body },
            variables: InvoiceEmailTemplate::VARIABLES
          }
        end

        def upsert
          template = scoped_template || current_hub.invoice_email_templates.new(structure: @structure, pole: @pole)
          if template.update(subject: params[:subject], body: params[:body])
            render json: { invoice_email_template: serialize(template) }
          else
            render_error("invalid", :unprocessable_content, messages: template.errors.full_messages)
          end
        end

        def destroy
          scoped_template&.destroy!
          head :no_content
        end

        private

        def scoped_template
          @structure = current_hub.structures.find(params.require(:structure_id))
          @pole = current_hub.poles.find(params[:pole_id]) if params[:pole_id].present?
          current_hub.invoice_email_templates.find_by(structure: @structure, pole: @pole)
        end

        def serialize(t)
          { id: t.id, structure_id: t.structure_id, pole_id: t.pole_id, subject: t.subject, body: t.body&.body&.to_html.to_s,
            updated_at: t.updated_at }
        end
      end
    end
  end
end
