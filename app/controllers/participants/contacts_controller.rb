module Participants
  # #1016 (ISC-852) — les COORDONNÉES du contact, corrigées depuis l'inscription.
  #
  # Règle Michael du 2026-09-01 : ce qu'un coordinateur doit faire dans sa fonction
  # se fait depuis l'outil Formation, PAR APPARTENANCE AU PROJET, sans grant de
  # lentille. Mohammad coordonne les formations sans porter `contacto` ; corriger
  # un e-mail mal saisi ou un téléphone manquant ne doit pas lui demander une
  # lentille CRM. Ce contrôleur vit donc dans Projecto (ApplicationController), pas
  # dans le namespace Contacto.
  #
  # L'accès tient à UNE chose : le contact modifiable est celui du PARTICIPANT
  # VISIBLE (`visible_recording!("Participant")`), jamais un `contact_id` porté par
  # la requête. Un non-membre d'un projet `invite_only` et un utilisateur d'un
  # autre hub tombent en 404 sur le participant — le contact n'est jamais atteint.
  class ContactsController < ApplicationController
    include RegistrationEditable

    before_action :require_hub

    def update
      recording = visible_recording!("Participant", params[:participant_id])
      # #1170 (ISC-1072) — LA GARDE NE TIENT PLUS PAR LA VISIBILITÉ. Le contact
      # corrigé ici est un Contact DU HUB : il ne porte pas forcément de recording,
      # donc `ProjectWriteGuarded` ne le voit pas passer. Sa protection était « on
      # ne l'atteint que par un participant VISIBLE » — vrai tant qu'un projet
      # `invite_only` était invisible. Depuis le 2026-09-09 il ne l'est plus, et
      # la garde se demande explicitement, sur le projet de l'inscription.
      exiger_ecriture!(recording.bucket)
      contact = recording.recordable.contact

      if contact.update_coordinates(coordinates_params, actor: Current.user, source: "academio.registration")
        redirect_to edit_participant_path(recording, ancienne: params[:ancienne].presence), notice: t("flash.contacts.updated")
      else
        # Le doublon d'e-mail se lit SUR la fiche, avec les valeurs saisies : on
        # re-rend l'écran d'inscription plutôt que de renvoyer la personne sur une
        # page vidée de sa correction.
        @contact = contact
        @duplicate_contact = contact.email_twin_in_hub
        load_registration!(params[:participant_id])
        render "participants/edit", status: :unprocessable_content
      end
    end

    private

    # La liste blanche vit dans ContactAttributesWritable (source unique partagée avec
    # Contacto/Adminland) — jamais recopiée ici. Coordonnées seulement : ni les
    # étiquettes, ni les liens d'organisation, ni les notes riches, ni le `kind`.
    def coordinates_params
      params.require(:contact).permit(*ContactAttributesWritable::COORDINATE_FIELDS)
    end
  end
end
