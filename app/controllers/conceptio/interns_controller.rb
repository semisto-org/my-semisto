module Conceptio
  # 2026-10-27 (Michael) — « Dans l'outil Design Labs, une section Stagiaires
  # dans laquelle on accède à la liste des stagiaires et leur emplacement sur la
  # carte. Pour chaque stagiaire potentiel, ses coordonnées et sa présentation. »
  #
  # Un stagiaire potentiel = un contact du hub invité (`Contact#internship_invited`)
  # dont le membre s'est rendu disponible depuis son profil My Semisto. Les
  # coordonnées et la présentation sont celles de son PROFIL (le membre les tient
  # à jour lui-même), l'e-mail et le téléphone du contact en secours.
  #
  # Les invité·es qui n'ont pas (encore) activé leur disponibilité suivent, à part :
  # savoir qui a été invité sans réponse est la question suivante de l'équipe.
  class InternsController < BaseController
    def index
      invited = current_hub.contacts.people.invited_to_intern.includes(member: { avatar_image_attachment: :blob })
      @interns, @waiting = invited.partition { |c| c.member&.internship_available? }
      @interns.sort_by! { |c| -c.member.internship_available_since.to_i }
      @waiting.sort_by! { |c| c.display_name.downcase }
      @requests_count = hub_design_projects.design_requests.count
      @projects_count = hub_design_projects.design_in_progress.count
      @contacts_visible = Current.user.granted?("contacto", hub: current_hub)
    end
  end
end
