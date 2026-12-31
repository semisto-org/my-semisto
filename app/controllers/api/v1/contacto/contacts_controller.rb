module Api
  module V1
    module Contacto
      # Parité interface ↔ API — LA FICHE CONTACT telle que Contacto l'écrit.
      #
      # Jumeau de `Contacto::ContactsController` (concern `ContactsManageable`),
      # et il inclut le MÊME concern d'écriture (`ContactAttributesWritable` :
      # liste blanche des champs, étiquettes `tag_list`, organisations liées
      # `organisation_ids` / `new_organisation_names`). Ce que `POST /recordings`
      # (type Contact) et `PATCH /recordings/{id}` ne savent pas faire : les
      # étiquettes, les organisations liées, les notes, la suppression de la
      # fiche, et l'ouverture du portail My Semisto.
      #
      # Porte : le scope `contacto` (qui exige le grant Contacto du porteur),
      # contacts du hub courant seulement. Corps : `contact: { first_name, … }`.
      # Commenter une fiche passe par `POST /recordings/{id}/comments`, fusionner
      # par `POST /recordings/{id}/merge`.
      class ContactsController < BaseController
        include ContactAttributesWritable

        before_action { require_scope!(:contacto) }
        # A long list is several calls: each site is asked in its own job.
        LOGOS_MAX = 100

        before_action :set_contact, only: %i[show update destroy portal_access]

        PER_PAGE = 100

        # La liste de Contacto : `q` cherche dans tous les champs (comme l'écran),
        # `email` retrouve une adresse exacte, `kind` filtre. Paginé par 100.
        def index
          scope = Current.hub.contacts.outside_demo
          scope = scope.complete_search(params[:q]) if params[:q].present?
          scope = scope.where("LOWER(contacts.email) = ?", params[:email].to_s.strip.downcase) if params[:email].present?
          scope = scope.where(kind: params[:kind]) if Contact::KINDS.include?(params[:kind])
          page = [ params[:page].to_i, 1 ].max
          total = scope.count
          contacts = scope.sorted_by_poster_name.includes(:tags, :recording, logo_attachment: :blob).offset((page - 1) * PER_PAGE).limit(PER_PAGE)
          render json: { contacts: contacts.map { |c| contact_json(c) }, page: page, per_page: PER_PAGE, total: total }
        end

        def show
          render json: contact_json(@contact)
        end

        # 2026-10-22 — les fiches qui décrivent probablement la même personne
        # (`ContactDuplicates`). Lecture seule : la fusion passe par
        # `POST /recordings/{recording_id}/merge`.
        def duplicates
          groups = ContactDuplicates.of_the_hub(Current.hub)
          render json: {
            groups: groups.map { |g|
              { kind: g.kind, reasons: g.reasons, to_keep: g.to_keep.contact.id,
                records: g.records.map { |f|
                  c = f.contact
                  { id: c.id, recording_id: c.recording&.id, name: c.display_name, email: c.email, phone: c.phone,
                    vat_number: c.vat_number, member_id: c.member_id, created_at: c.created_at, links: f.links }
                } }
            },
            groups_total: groups.size,
            extra_records_total: groups.sum { |g| g.records.size - 1 }
          }
        end

        def create
          @contact = Current.hub.contacts.new(contact_params)
          return render_invalid(ActiveRecord::RecordInvalid.new(@contact)) unless @contact.save

          sync_associations!(@contact)
          render json: contact_json(@contact.reload), status: :created
        end

        def update
          @contact.assign_attributes(contact_params)
          return render_invalid(ActiveRecord::RecordInvalid.new(@contact)) unless @contact.save

          sync_associations!(@contact)
          render json: contact_json(@contact.reload)
        end

        # The websites and logos of many organisations at once. `items`: contact_id,
        # and `website_url` (its logo is then searched there) and/or `image_url`
        # (the address of the very picture to keep). Background jobs, one each.
        def logos
          items = Array(params[:items]).first(LOGOS_MAX).filter_map { |i| i.permit(:contact_id, :website_url, :image_url) if i.respond_to?(:permit) }
          found = Current.hub.contacts.organisations.where(id: items.pluck(:contact_id)).index_by { |c| c.id.to_s }
          refused = []
          queued = items.count do |item|
            contact = found[item[:contact_id].to_s]
            error = contact ? queue_logo(contact, item) : "not_found"
            refused << { contact_id: item[:contact_id], error: error } if error
            error.nil?
          end
          render json: { queued: queued, refused: refused }, status: :accepted
        end

        # Comme l'écran : la fiche est SUPPRIMÉE (`Contact#destroy`), pas mise à
        # la corbeille. Pour un retrait réversible : `DELETE /recordings/{id}`.
        def destroy
          return render_invalid(ActiveRecord::RecordInvalid.new(@contact)) unless @contact.destroy

          head :no_content
        end

        # P.0 — ouvrir l'accès My Semisto (admin du hub, contact avec e-mail).
        # `Contact#promote_to_member!` envoie le mail de bienvenue ; un contact
        # déjà membre répond `already_member: true` sans rien renvoyer.
        def portal_access
          require_api_admin!
          return if performed?
          return render_error("email_required", :unprocessable_content) if @contact.email.blank?

          enrollment = @contact.promote_to_member!(send_welcome: true)
          if enrollment
            recording = @contact.recording || @contact.send(:ensure_recording) || @contact.recording
            recording&.record_event!(actor: Current.user, action: "my_semisto.portal_enabled",
                                     details: { member_id: enrollment.member_id, contact_id: @contact.id })
          end
          render json: contact_json(@contact.reload).merge(already_member: enrollment.nil?)
        end

        private

        # nil when all is well, else why not. Saving a new website queues its search.
        def queue_logo(contact, item)
          image_url = item[:image_url].presence
          contact.website_url = item[:website_url] if item.key?(:website_url)
          searches = contact.website_url_changed?
          return "invalid" unless contact.save

          contact.record_update_event!(actor: Current.user, source: "contacto")
          if image_url then OrganisationLogoJob.perform_later(contact, image_url: image_url)
          elsif !searches then OrganisationLogoJob.perform_later(contact)
          end
          nil
        end

        def set_contact
          return if performed?

          @contact = Current.hub.contacts.find(params[:id])
        end

        def contact_json(contact)
          {
            id: contact.id, recording_id: contact.recording&.id, kind: contact.kind,
            first_name: contact.first_name, last_name: contact.last_name,
            organisation_name: contact.organisation_name, email: contact.email, phone: contact.phone,
            region: contact.region, linkedin_url: contact.linkedin_url, website_url: contact.website_url,
            logo_url: OrganisationLogo.url(contact), vat_number: contact.vat_number, notes: contact.notes,
            internship_invited: contact.internship_invited, internship_available: contact.member&.internship_available || false,
            tags: contact.tags.map(&:name),
            organisation_ids: contact.person? ? contact.linked_organisations.map(&:id) : []
          }
        end
      end
    end
  end
end
