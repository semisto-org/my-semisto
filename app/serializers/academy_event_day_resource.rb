# v2 : le Jour J d'une session (`GET /api/v1/my/academy/sessions/:id/day-of`),
# lu par `Academio::AttendancePage` comme la v1 `participant_lists/day_of#show` :
# la séance montrée, les autres séances, les inscrit·es qui ont une place (par
# nom) avec leurs remarques et leur arrivée, le compteur, les adresses pour
# « Écrire au groupe » et les formateur·rices à joindre.
class AcademyEventDayResource
  include Alba::Resource

  root_key :academy_jour_j

  attribute(:session) { |page| AcademyAttendancesSupport.session(page, params[:lecture]) }
  attribute(:entete) { |page| AcademyAttendancesSupport.entete(page, params[:lecture]) }
  attribute(:seance) { |page| page.seance && AcademyAttendancesSupport.seance(page, page.seance) }
  attribute(:seances) { |page| page.seances.map { |rec| AcademyAttendancesSupport.seance(page, rec) } }

  attribute :personnes do |page|
    page.personnes.map do |rec|
      { id: rec.id, nom: rec.recordable.contact.display_name, remarques: rec.recordable.remarks.presence, arrive: page.arrive?(rec) }
    end
  end

  attribute(:arrives) { |page| page.seance ? page.arrived_count : 0 }

  attribute :ecrire_au_groupe do |page|
    page.personnes.map { |rec| rec.recordable.contact.email }.compact_blank.uniq
  end

  attribute :formateurs do |page|
    page.formateurs.map do |contact|
      { id: contact.id, nom: contact.display_name, telephone: contact.phone.presence, email: contact.email.presence }
    end
  end
end
