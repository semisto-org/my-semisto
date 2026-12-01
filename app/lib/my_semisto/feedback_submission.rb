module MySemisto
  # ISC-270 — soumission d'un AVIS de séance PAR UN MEMBRE inscrit (parité legacy
  # `Academy::SessionFeedback`). L'auteur est le CONTACT du membre dans le hub de
  # l'activité (résolu via le Participant ; créé au besoin comme à l'inscription).
  # Le feedback est composé via la spine (bucket = activité, parent = la séance).
  #
  # Règles (re-prouvées AC-1→11) :
  #   - la séance doit appartenir à CETTE activité                → 422 (invalid_session)
  #   - la séance doit être passée ou en cours (jamais future)    → 422 (future_session)
  #   - note dans 1–5                                             → 422 (invalid_rating)
  #   - recommandation requise (oui/non)                          → 422 (recommend_required)
  #   - commentaire optionnel (défaut "")
  #   - un seul avis par séance × auteur                          → 409 (duplicate)
  class FeedbackSubmission
    Result = Struct.new(:status, :message, :feedback, keyword_init: true) do
      def ok? = status == :ok
    end

    def self.call(...) = new(...).call

    # `contact:` — l'auteur déjà connu (le lien personnel de l'email de retour,
    # sans connexion) : il remplace la résolution par le membre.
    def initialize(activity:, session_id:, rating:, would_recommend:, member: nil, contact: nil, comment: nil)
      @activity        = activity
      @member          = member
      @contact         = contact
      @session_id      = session_id
      @rating          = rating
      @would_recommend = would_recommend
      @comment         = comment.to_s
    end

    def call
      entry = resolve_session
      return failure(:unprocessable_entity, :invalid_session) if entry.nil?
      return failure(:unprocessable_entity, :future_session) unless started?(entry)

      recommend = cast_recommend(@would_recommend)
      return failure(:unprocessable_entity, :recommend_required) if recommend.nil?

      rating = Integer(@rating, exception: false)
      return failure(:unprocessable_entity, :invalid_rating) unless SessionFeedback::RATING_RANGE.cover?(rating)

      contact = resolve_contact
      return failure(:conflict, :duplicate) if already_reviewed?(entry, contact)

      feedback = SessionFeedback.new(
        schedule_entry: entry, contact: contact,
        rating: rating, comment: @comment, would_recommend: recommend
      )
      return failure(:conflict, :duplicate) unless feedback.valid?

      Recording.compose!(
        bucket: @activity, creator: @activity.creator, parent: entry.recording,
        recordable: feedback, title: entry.recording.title
      )
      Result.new(status: :ok, message: I18n.t("my_semisto.academy.feedback.thanks_flash"), feedback: feedback)
    end

    private

    # La séance ciblée si (et seulement si) c'est une séance VIVANTE de cette activité.
    def resolve_session
      Recording.active
               .where(recordable_type: "ScheduleEntry", bucket_id: @activity.id, recordable_id: @session_id)
               .first&.recordable
    end

    # Passée OU en cours : la séance a commencé. Une séance sans date n'est jamais éligible.
    def started?(entry, now = Time.current)
      entry.starts_at.present? && entry.starts_at <= now
    end

    # Contact du membre dans le hub de l'activité : via le Participant si présent
    # (aucune création), sinon apparié/créé comme à l'inscription (member_id OU email).
    def resolve_contact
      return @contact if @contact

      participant = MySemisto::MemberParticipant.for(@member, @activity)
      return participant.contact if participant&.contact

      Contact.find_or_create_by!(hub: @activity.hub, member: @member) do |c|
        c.kind = "person"
        c.email = @member.email
        c.first_name = @member.name.to_s.split(/\s+/).first
      end
    end

    def already_reviewed?(entry, contact)
      SessionFeedback.where(schedule_entry_id: entry.id, contact_id: contact.id).exists?
    end

    # "1"/"0"/true/false → true/false ; "" ou nil → nil (non renseigné → 422).
    def cast_recommend(raw)
      return nil if raw.nil? || raw == ""
      ActiveModel::Type::Boolean.new.cast(raw)
    end

    def failure(status, key)
      Result.new(status: status, message: I18n.t("my_semisto.academy.feedback.errors.#{key}"), feedback: nil)
    end
  end
end
