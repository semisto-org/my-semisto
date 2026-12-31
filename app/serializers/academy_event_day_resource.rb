# v2 : le Jour J d'une session (`GET /api/v1/my/academy/sessions/:id/day-of`),
# lu par `Academio::AttendancePage` comme la v1 `participant_lists/day_of#show` :
# la séance montrée, les autres séances, les inscrit·es qui ont une place (par
# nom) avec leurs remarques et leur arrivée, le compteur, les adresses pour
# « Écrire au groupe » et les formateur·rices à joindre.
class AcademyEventDayResource
  include Alba::Resource

  root_key :academy_event_day

  attribute(:session) { |page| AcademyAttendancesSupport.session(page, params[:reading]) }
  attribute(:header) { |page| AcademyAttendancesSupport.header(page, params[:reading]) }
  attribute(:class_session) { |page| page.class_session && AcademyAttendancesSupport.class_session(page, page.class_session) }
  attribute(:class_sessions) { |page| page.class_sessions.map { |rec| AcademyAttendancesSupport.class_session(page, rec) } }

  attribute :people do |page|
    page.people.map do |rec|
      { id: rec.id, name: rec.recordable.contact.display_name, remarks: rec.recordable.remarks.presence, arrived: page.arrived?(rec) }
    end
  end

  attribute(:arrived) { |page| page.class_session ? page.arrived_count : 0 }

  attribute :write_to_group do |page|
    page.people.map { |rec| rec.recordable.contact.email }.compact_blank.uniq
  end

  attribute :trainers do |page|
    page.trainers.map do |contact|
      { id: contact.id, name: contact.display_name, phone: contact.phone.presence, email: contact.email.presence }
    end
  end
end
