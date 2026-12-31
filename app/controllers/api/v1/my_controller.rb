module Api
  module V1
    # ISC-410 — les vues du matin : mes timesheets, mes bookmarks. Les mêmes
    # règles que l'écran (time_tracking du projet respecté, ordre du marque-page).
    class MyController < BaseController
      include ::Academio::ContactsDirectory

      def timesheets
        recordings = visible_recordings.where(recordable_type: "Timesheet")
          .preload(:recordable, :bucket).order(created_at: :desc)
          .select { |r| r.recordable.user_id == Current.user.id && r.bucket&.time_tracking_enabled? }
        render json: {
          timesheets: recordings.map { |r|
            t = r.recordable
            # #1242 — `beyond_package` : les heures facturables passées AU-DELÀ
            # du forfait du client. Elles restent comptées dans `billable` (le
            # drapeau qualifie, il n'exclut pas) et dans `total_hours` ; c'est un
            # total séparé, jamais une soustraction.
            { id: r.id, project: r.bucket&.name, project_id: r.bucket_id, worked_on: t.worked_on,
              hours: t.hours.to_f, billable: t.billable, beyond_package: t.beyond_package,
              description: t.description, phase: t.phase }
          },
          total_hours: recordings.sum { |r| r.recordable.hours.to_f }
        }
      end

      # `id` is the element's own id (its recording, or the email conversation);
      # `bookmark_id` is what DELETE /my/bookmarks/:id takes. `type_label`: the
      # type in French; `title` may be missing (a comment); `link`: React path
      # relative to `/app` when the screen exists (else null → the /ouvrir door).
      def bookmarks
        marks = my_bookmarks.order(created_at: :desc, id: :desc).to_a
        ids = marks.group_by(&:bookmarkable_type).transform_values { |l| l.map(&:bookmarkable_id) }
        found = {
          "Recording" => bookmarked_recordings(ids["Recording"]).merge(bookmarked_contacts(ids["Recording"])),
          "MailConversation" => bookmarked_conversations(ids["MailConversation"])
        }
        render json: { bookmarks: marks.filter_map { |m| found.dig(m.bookmarkable_type, m.bookmarkable_id)&.merge(bookmark_id: m.id) } }
      end

      # Taking one off, whatever it is on, even what I may no longer open.
      def remove_bookmark
        my_bookmarks.find(params[:id]).destroy!
        head :no_content
      end

      private

      def my_bookmarks = Bookmark.where(user: Current.user)

      def bookmarked_recordings(ids)
        return {} if ids.blank?

        visible_recordings.where(id: ids).where.not(recordable_type: "Contact").preload(:bucket, :parent, :recordable).to_h do |r|
          [ r.id, { id: r.id, type: r.recordable_type, type_label: type_label(r), title: r.title, detail: nil, project: r.bucket&.name, project_id: r.bucket_id, link: LinkV2.app_path(r) } ]
        end
      end

      # A contact is stored in the HQ project but opens by its lens: Contacts, or
      # Academy for those of its directory.
      def bookmarked_contacts(ids)
        cards = Recording.where(id: ids, recordable_type: "Contact").pluck(:recordable_id, :id).to_h
        return {} if cards.empty?

        base, contacts =
          if @current_api_token.scope?(:contacto, Current.hub) then [ "/contacts", current_hub.contacts ]
          elsif @current_api_token.scope?(:academio, Current.hub) then [ "/academy/contacts", academy_contacts ]
          else return {}
          end
        contacts.where(id: cards.keys).to_h do |c|
          [ cards[c.id], { id: cards[c.id], type: "Contact", type_label: Contact.model_name.human.upcase_first, title: c.display_name, detail: nil, project: nil, project_id: nil, link: "#{base}/#{c.id}" } ]
        end
      end

      def bookmarked_conversations(ids)
        return {} if ids.blank? || !@current_api_token.scope?(:mail, Current.hub)

        MailSpace.new(user: Current.user, hub: current_hub, private: !impersonating?).conversations.where(id: ids).includes(:mailbox).to_h do |c|
          letter = c.mail_newsletter_id.present?
          [ c.id, { id: c.id, type: "MailConversation", type_label: letter ? "Newsletter" : "Mail", title: c.subject.presence,
                    detail: [ c.correspondent_name.presence || c.correspondent_email, c.mailbox.name ].compact_blank.join(" · "),
                    project: nil, project_id: nil, link: "/mail#{'/newsletters' if letter}/conversations/#{c.id}" } ]
        end
      end

      def type_label(recording)
        recording.recordable_type.safe_constantize&.model_name&.human&.upcase_first || recording.recordable_type
      end
    end
  end
end
