module Api
  module V1
    # The register of decisions (Michael, 2026-12-24): `DecisionRegister`, the
    # whole of it, the screen filters what it holds.
    class DecisionsController < BaseController
      before_action { require_scope!(:projecto) }

      def index
        items = register.search(params[:q])
        visible = register.items.filter_map { |i| i.record&.id }.to_set
        render json: {
          decisions: items.map { |i| serialize(i, visible) },
          poles: current_hub.poles.order(:id).map { |p| { id: p.id, name: p.label } },
          # Only the types that have an edition with a decision.
          meeting_types: register.items.filter_map { |i| i.entry.meeting_type }.uniq.sort_by(&:name).map { |t| { id: t.id, name: t.name } },
          people: current_hub.users.where(kind: "human").par_nom.map { |u| { id: u.id, name: u.display_name } }
        }
      end

      private

      def register = @register ||= DecisionRegister.new(hub: current_hub, viewer: Current.user)

      def serialize(item, visible)
        d = item.record
        recording = item.entry.recording
        next_one = d&.superseded_by
        {
          id: d&.id,
          key: d ? "d#{d.id}" : "m#{recording.id}-#{Digest::MD5.hexdigest(item.text).first(10)}",
          subject: item.subject,
          outcome: item.outcome,
          minutes_line: (item.text unless d),
          recording_id: recording.id,
          meeting: recording.title,
          meeting_type_id: item.entry.meeting_type_id,
          meeting_type: item.entry.meeting_type&.name,
          date: item.entry.starts_at.to_date.iso8601,
          pole_id: item.pole&.id,
          pole: item.pole&.label,
          pole_key: item.pole&.canonical_key,
          # Chosen on the decision itself (nil: the meeting's own, `meeting_pole`).
          own_pole_id: d&.pole_id,
          meeting_pole: item.meeting_pole&.label,
          owner_id: d&.owner_id,
          owner: d&.owner&.display_name,
          # What replaced it may sit in a meeting this person does not see.
          superseded_by: next_one && { id: (next_one.id if visible.include?(next_one.id)), subject: (next_one.subject if visible.include?(next_one.id)) },
          can_write: writable?(recording.bucket)
        }
      end

      def writable?(bucket)
        (@writable ||= {})[bucket] ||= bucket.writable_by?(Current.user) ? :yes : :no
        @writable[bucket] == :yes
      end
    end
  end
end
