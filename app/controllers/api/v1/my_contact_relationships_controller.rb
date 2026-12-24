module Api
  module V1
    # The « Relation » tab of a contact's card (Michael, 2026-12-24, CRM lot 1).
    #
    #   GET    /my/contacts/:id/relationship                    the feed, the next actions, the referent, the organisations
    #   POST   /my/contacts/:id/interactions                    note a call, a meeting, an email, a visit or a note
    #   PATCH  /my/contacts/:id/interactions/:interaction_id    correct one's own
    #   DELETE /my/contacts/:id/interactions/:interaction_id    remove one's own
    #   PATCH  /my/contacts/:id/referent                        who follows the relationship (user_id, null for nobody)
    #   PATCH  /my/contacts/:id/organisations/:organisation_id  the person's role there
    #   GET    /my/contacts/:id/nova-summary                    « Où en est-on » by Nova (lot 4): null, working, ready or failed
    #   POST   /my/contacts/:id/nova-summary                    ask her for it again
    #   GET    /my/contacts/task-places                         where a next action may go
    #   GET    /my/contacts/task-people?place=                  who may be given it there
    #   POST   /my/contacts/:id/tasks                           a next action, as a task or a reminder
    #   POST   /my/contacts/:id/tasks/:task_id/done             checked where it lives
    #
    # The Contacts lens (`contacto`) in the current hub, as the card itself.
    # Writing is refused while an account is borrowed: what was said with
    # someone is signed by whoever said it.
    class MyContactRelationshipsController < BaseController
      before_action { require_scope!(:contacto) }
      before_action :refuse_impersonation!, except: %i[show places people nova_summary]
      before_action :load_contact, except: %i[places people]

      rescue_from(TaskPlaces::Refused, Project::ReadOnlyAccess) { render_error("place_refused", :unprocessable_content) }

      def show
        render json: { contact_relationship: relationship.as_json }
      end

      def nova_summary
        render json: { nova_summary: nova_json(@contact.nova_summary) }
      end

      def ask_nova_summary
        return render_error("nova_unavailable", :service_unavailable) unless MailNova.available?

        render json: { nova_summary: nova_json(ContactNovaSummary.ask!(@contact, by: Current.user)) }, status: :accepted
      end

      def create_interaction
        interaction = @contact.interactions.new(author: Current.user, **interaction_params)
        interaction.occurred_at ||= Time.current
        return invalid(interaction) unless interaction.save

        interaction.tell!
        render json: { interaction: ContactRelationshipResource.interaction(interaction, viewer: Current.user) }, status: :created
      end

      def update_interaction
        interaction = own_interaction or return
        before = interaction.mentioned_users
        return invalid(interaction) unless interaction.update(interaction_params)

        interaction.tell!(already: before)
        render json: { interaction: ContactRelationshipResource.interaction(interaction, viewer: Current.user) }
      end

      def destroy_interaction
        interaction = own_interaction or return
        interaction.destroy!
        head :no_content
      end

      def referent
        user_id = params[:user_id].presence
        user = user_id && ContactRelationshipPeople.of(current_hub).find_by(id: user_id)
        return render_error("not_found", :unprocessable_content) if user_id && user.nil?

        @contact.update!(referent: user)
        render json: { referent: user && ContactRelationshipResource.person(user) }
      end

      def organisation_role
        link = @contact.links_as_person.find_by!(organisation_contact_id: params[:organisation_id])
        return invalid(link) unless link.update(role: params[:role])

        render json: { role: link.role }
      end

      def places = render(json: { places: task_places.places })

      def people = render(json: { people: task_places.people(params.require(:place)) })

      def create_task
        return render_error("title_missing", :unprocessable_content) if params[:title].blank?

        task = ContactTask.transaction do
          made = task_places.make!(title: params[:title], place: params[:place], due_on: params[:due_on], assignee_id: params[:assignee_id], notes: task_notes)
          @contact.contact_tasks.create!(author: Current.user, **made)
        end
        render json: { task: ContactRelationshipResource.task(task) }, status: :created
      rescue TodoComposer::NotProjectMembers
        render_error("not_a_member", :unprocessable_content)
      end

      def complete_task
        task = ContactTask.visible_to(Current.user, current_hub).where(contact: @contact).find(params[:task_id])
        task.complete!(by: Current.user)
        render json: { task: ContactRelationshipResource.task(task.reload) }
      end

      private

      def load_contact
        @contact = current_hub.contacts.find(params[:id])
      end

      def relationship
        ContactRelationshipResource.new(@contact, user: Current.user, hub: current_hub,
                                                  mail_space: lens?(:mail) ? MailSpace.new(user: Current.user, hub: current_hub, private: !impersonating?) : nil,
                                                  academy_projects: lens?(:academio) ? accessible_projects : nil)
      end

      def nova_json(summary)
        return { state: nil, available: MailNova.available? } unless summary

        { state: summary.state, body: summary.state == "ready" ? summary.body : nil, at: summary.updated_at.iso8601,
          asker: summary.asker && ContactRelationshipResource.person(summary.asker), outdated: summary.state == "ready" && summary.outdated?,
          available: MailNova.available? }
      end

      def lens?(name) = @current_api_token.scope?(name, Current.hub)

      def interaction_params
        attributes = params.permit(:kind, :occurred_at, :body).to_h.symbolize_keys
        attributes[:occurred_at] = parse_time(attributes[:occurred_at]) if attributes.key?(:occurred_at)
        attributes
      end

      # A day alone is noted at noon of that day, in the hub's time: never on the
      # day before once read in UTC.
      def parse_time(value)
        return nil if value.blank?
        return Time.zone.parse("#{value} 12:00") if value.to_s.match?(/\A\d{4}-\d{2}-\d{2}\z/)

        Time.zone.parse(value.to_s)
      rescue ArgumentError
        nil
      end

      def own_interaction
        interaction = @contact.interactions.find(params[:interaction_id])
        return interaction if interaction.author_id == Current.user.id

        render_error("author_only", :forbidden)
        nil
      end

      def task_places = TaskPlaces.new(Current.user, current_hub)

      def task_notes
        link = "#{request.base_url}/app/contacts/#{@contact.id}"
        I18n.t("contact_tasks.notes_html", link: %(<a href="#{ERB::Util.html_escape(link)}">#{ERB::Util.html_escape(@contact.display_name)}</a>))
      end

      def invalid(record)
        render_error("invalid", :unprocessable_content, messages: record.errors.full_messages)
      end

      def refuse_impersonation!
        render_error("impersonation_refused", :forbidden) if !performed? && impersonating?
      end
    end
  end
end
