# v2 : la fiche d'une activité dans l'Espace Membre, ce que rend l'écran My
# Semisto `MySemisto::AcademyController#show` (`academy/show` et ses partiels).
#
# Aucune règle n'est réécrite ici : l'activité doit être dans
# `MySemisto::AccessibleActivities` (sinon 404, jamais 403), les droits sont
# ceux de `MySemisto::ActivityRights`, la session vedette, la frise, les
# documents et le trombinoscope sont chargés comme le fait
# `MySemisto::RecordLoader`, et les phrases sont celles des helpers de la v1.
# Un formateur sans inscription n'a rien à faire ici : la v1 l'envoie sur sa
# page de l'Espace formateur, l'écran React aussi (`trainer_space`).
#
# Les gestes se font ici : l'avis sur une session (`feedback`, ISC-270), le
# covoiturage (ISC-272/273/274) et, pour un formateur qui lit aussi la fiche
# (accès accordé, sans inscription), le dépôt et le retrait de documents et
# l'album photo d'une session (`trainer_tools`, ISC-267/269).
class MemberActivityScreen
  include MySemistoHelper

  URLS = Rails.application.routes.url_helpers
  # Les helpers de la v1 hors du portail (`web_link`, `participant_payment_state`, `eur_cents`).
  H = ApplicationController.helpers

  attr_reader :member, :activity

  # `screen` : la requête vient de l'écran (cookie de session). Le
  # trombinoscope (e-mails et téléphones d'autres personnes) ne sort que là,
  # jamais vers un jeton Bearer.
  def initialize(member, activity, impersonation: false, screen: true, now: Time.current)
    @member = member
    @activity = activity
    @impersonation = impersonation
    @screen = screen
    @now = now
  end

  def rights = @rights ||= MySemisto::ActivityRights.for(member, activity)

  def as_json(*)
    return { id: activity.id, trainer_space: "/app/member/trainer/#{activity.id}" } if rights.trainer_only?

    total = dated.size
    pct = total.positive? ? (past_count * 100.0 / total).round : 0
    {
      id: activity.id,
      trainer_space: nil,
      name: activity.name,
      eyebrow: activity.training_type&.name.presence || t("my_semisto.academy.eyebrow"),
      album_url: H.web_link(activity.photo_album_url),
      progress: total > 1 ? { label: t("my_semisto.academy.progress", done: past_count, total: total), percent: pct } : nil,
      registration: registration,
      featured: featured && featured_json,
      sessions: sessions.size > 1 ? sessions.each_with_index.map { |r, i| session_json(r, i + 1) } : [],
      program: AcademySessionProgramResource.for_member(activity),
      general_documents: (documents_by_session[nil] || []).map { document_json(_1) },
      documents_empty: documents_by_session.values.flatten.empty?,
      carpooling: carpooling,
      trainer_tools: trainer_tools,
      participants: participants,
      whatsapp_url: my_semisto_whatsapp_url(t("my_semisto.whatsapp.message_activity", title: activity.name)),
      v1_href: "/my/academy/#{activity.id}"
    }
  end

  private

  def t(...) = I18n.t(...)
  def l(...) = I18n.l(...)

  def sessions = @sessions ||= MySemisto::AcademySessions.for(activity)
  def dated = @dated ||= sessions.select { _1.recordable.starts_at.present? }
  def past_count = dated.count { my_semisto_session_state(_1.recordable, @now) == :past }
  def documents_by_session = @documents_by_session ||= MySemisto::ActivityDocuments.for(activity).group_by(&:schedule_entry_id)

  # `RecordLoader#featured_session` : l'unique session (même passée), sinon la
  # prochaine qui n'est ni passée ni annulée, sinon la plus récente des passées.
  def featured
    return @featured if defined?(@featured)
    @featured =
      if sessions.one? then sessions.first
      else
        upcoming = dated.reject { %i[past cancelled].include?(my_semisto_session_state(_1.recordable, @now)) }
        upcoming.min_by { _1.recordable.starts_at } || dated.max_by { _1.recordable.starts_at } || sessions.first
      end
  end

  def featured_json
    entry = featured.recordable
    state = my_semisto_session_state(entry, @now)
    index = sessions.index(featured).to_i + 1
    appointment = my_semisto_session_meeting_point(entry)
    {
      id: entry.id,
      state: state.to_s,
      eyebrow: my_semisto_featured_eyebrow(state),
      countdown: my_semisto_session_countdown(entry, @now),
      heading: featured.title.present? ? t("my_semisto.academy.featured.heading", n: index, topic: featured.title) : fallback(index),
      dates: my_semisto_session_dates(entry),
      appointment: appointment && t("my_semisto.academy.featured.rdv", details: appointment),
      **session_body(entry)
    }
  end

  # Une ligne de la frise « Toutes les sessions » (`_session_timeline_row`).
  def session_json(recording, index)
    entry = recording.recordable
    state = my_semisto_session_state(entry, @now)
    pill =
      if state == :cancelled then :cancelled
      elsif state == :past then :past
      elsif recording == featured then :next
      else :upcoming
      end
    {
      id: entry.id,
      index: index,
      topic: recording.title.presence || fallback(index),
      dates: my_semisto_date_range(entry.starts_at&.to_date, entry.ends_at&.to_date),
      state: state.to_s,
      pill: { key: pill.to_s, label: t("my_semisto.academy.timeline.state_#{pill}") },
      **session_body(entry)
    }
  end

  def session_body(entry)
    {
      notes_html: rich(entry.notes),
      practical: practical(entry),
      album_url: H.web_link(entry.photo_album_url),
      # Le lien tel qu'enregistré, pour le formulaire du formateur (`_session_album`).
      album_input: can_upload? ? entry.photo_album_url.to_s : nil,
      documents: (documents_by_session[entry.id] || []).map { document_json(_1) },
      feedback: feedback(entry)
    }
  end

  # `_session_feedback` (ISC-270) : pour un·e inscrit·e, l'avis déjà donné (non
  # modifiable), ou le formulaire sur une session commencée ; rien sinon.
  def feedback(entry)
    return nil unless rights.registered?
    if (mine = my_feedbacks[entry.id])
      return { state: "done", rating: mine.rating, would_recommend: mine.would_recommend, comment: mine.comment.presence }
    end
    # En prise d'identité, on lit comme le membre, sans formulaire : le geste serait refusé.
    return nil if @impersonation
    %i[past ongoing].include?(my_semisto_session_state(entry, @now)) ? { state: "open" } : nil
  end

  def my_feedbacks
    @my_feedbacks ||=
      if (contact = participant&.contact)
        SessionFeedback.where(schedule_entry_id: sessions.map { _1.recordable.id }, contact_id: contact.id).index_by(&:schedule_entry_id)
      else
        {}
      end
  end

  def participant
    return @participant if defined?(@participant)
    @participant = rights.registered? ? MySemisto::MemberParticipant.for(member, activity) : nil
  end

  def fallback(index) = t("my_semisto.academy.featured.session_fallback", n: index)

  # Le texte riche passé au même assainisseur qu'ActionText, jamais brut.
  def rich(text) = text&.body.present? ? H.sanitize_action_text_content(text.body).to_s : nil

  # `_practical_infos` : le lieu de l'activité et celui de la session, les
  # repas, l'hébergement, le sac. Rien du tout quand aucun bloc n'est rempli.
  def practical(entry)
    locations = []
    if (place = activity.training_location)
      locations << { name: place.name, address: place.address.presence }
    end
    locations << { name: entry.location, address: nil } if entry.location.present?
    program = rich(entry.day_program)
    meals = rich(entry.meals_info)
    accommodation = rich(entry.accommodation_info)
    packing = Array(entry.packing_list)
    return nil if locations.empty? && program.nil? && meals.nil? && accommodation.nil? && packing.empty?
    { locations: locations, day_program_html: program, meals_html: meals, accommodation_html: accommodation, packing: packing }
  end

  def document_json(document)
    blob = document.file.blob
    {
      id: document.recording.id,
      name: document.name,
      meta: my_semisto_doc_meta(document),
      date: document.uploaded_at && l(document.uploaded_at.to_date, format: "%-d %b %Y"),
      download_url: blob && URLS.rails_blob_path(document.file, disposition: "attachment", only_path: true)
    }
  end

  # `_my_registration` (#1076) : l'état de paiement, dit comme l'écran de coordination.
  def registration
    return nil unless participant
    _classes, label, state = H.participant_payment_state(participant)
    label = t("my_semisto.academy.registration.free") if state == :free
    {
      state: state.to_s,
      label: label,
      amounts: participant.expected_cents.positive? ? t("my_semisto.academy.registration.amounts", paid: H.eur_cents(participant.paid_cents), expected: H.eur_cents(participant.expected_cents)) : nil
    }
  end

  # Le covoiturage (ISC-272/273, `_carpooling`) : pour un·e inscrit·e, tant que
  # l'activité n'est pas passée. Mon trajet, et les listes ANONYMISÉES des
  # autres (`MySemisto::CarpoolingParticipants` : le prénom, le lieu de départ,
  # et si le relais par e-mail est possible ; jamais d'adresse ni de téléphone).
  def carpooling
    return nil unless participant && my_semisto_activity_bucket(activity, @now.to_date) != :past
    others = MySemisto::CarpoolingParticipants.for(activity, exclude: participant)
    status = participant.carpooling.presence || "none"
    {
      can_act: !@impersonation,
      mine: {
        place: carpool_place(participant.departure_city, participant.departure_postal_code, participant.departure_country),
        status: { key: status, label: t("my_semisto.academy.carpooling.status.#{status}"), color: my_semisto_carpool_color(status) },
        city: participant.departure_city.to_s,
        postal_code: participant.departure_postal_code.to_s,
        # Un pays saisi ailleurs (fiche admin, inscription publique, reprise) hors
        # des 6 servis retombe sur la Belgique, comme le `select` de la v1.
        country: MySemistoHelper::MY_SEMISTO_CARPOOL_COUNTRIES.include?(participant.departure_country) ? participant.departure_country : "BE"
      },
      options: Participant::CARPOOLINGS.map { { key: _1, label: t("my_semisto.academy.carpooling.status.#{_1}"), color: my_semisto_carpool_color(_1) } },
      countries: MySemistoHelper::MY_SEMISTO_CARPOOL_COUNTRIES.map { { code: _1, label: t("my_semisto.academy.carpooling.countries.#{_1}") } },
      drivers: riders(:drivers, others[:drivers]),
      seekers: riders(:seekers, others[:seekers])
    }
  end

  def riders(group, list)
    {
      title: t("my_semisto.academy.carpooling.#{group}_title", count: list.size),
      riders: list.map { |r| { id: r.id, first_name: r.first_name, place: carpool_place(r.city, r.postal, r.country), contactable: r.contactable && !@impersonation } }
    }
  end

  def carpool_place(city, postal, country) = my_semisto_carpool_place(city: city, postal: postal, country: country)

  # Le formateur sur la fiche (`rights.can_upload?` : formateur ET non inscrit,
  # ISC-267) : le bloc « Ajouter un document », le retrait d'un document et
  # l'album de chaque session. En prise d'identité, on lit sans geste.
  def can_upload? = rights.can_upload? && !@impersonation

  # L'Espace formateur (`TrainerActivityScreen`) lit ses documents et ses gestes ici.
  public :document_json

  def trainer_tools
    return nil unless can_upload?
    {
      # Les octets passent par l'envoi direct réservé pour un document de formation (200 Mo, comme la v1).
      max_bytes: ApiDirectUpload.max_bytes("training_document"),
      sessions: sessions.each_with_index.map do |r, i|
        entry = r.recordable
        topic = r.title.presence || fallback(i + 1)
        { id: entry.id, label: t("my_semisto.academy.documents.session_option", topic: topic, date: my_semisto_date_range(entry.starts_at&.to_date, entry.ends_at&.to_date)) }
      end
    }
  end
  public :trainer_tools

  # Le trombinoscope (ISC-275) : absent tant que l'activité ne le partage pas,
  # et toujours pour un jeton (défense en profondeur : il reste à l'écran).
  def participants
    return nil unless @screen && activity.share_participant_directory
    MySemisto::ActivityParticipants.for(activity).map { |p| { name: p.name, email: p.email, phone: p.phone } }
  end
end
