module Api
  module V1
    # POST /api/v1/direct_uploads — réserver l'envoi d'un fichier (2026-10-22).
    # Le client PUT ensuite les octets à `upload_url` avec `headers`, tels quels et
    # sans jeton, puis passe `signed_id` à la pièce qui le reçoit (dépense, recette :
    # `documents: [signed_id]`). Voir `ApiDirectUpload`.
    class DirectUploadsController < BaseController
      def create
        blob = ApiDirectUpload.reserve!(
          user: Current.user, hub: current_hub,
          filename: params.require(:filename), byte_size: params.require(:byte_size),
          checksum: params.require(:checksum), content_type: params[:content_type], purpose: params[:purpose].presence
        )
        upload_url = blob.service_url_for_direct_upload
        headers = blob.service_headers_for_direct_upload
        render json: {
          signed_id: blob.signed_id,
          filename: blob.filename.to_s, content_type: blob.content_type, byte_size: blob.byte_size,
          upload_url: upload_url, headers: headers,
          expires_in_seconds: ActiveStorage.service_urls_expire_in.to_i,
          curl: curl_for(upload_url, headers, blob.filename.to_s)
        }, status: :created
      rescue ApiDirectUpload::Refused => e
        render_error(e.code, :unprocessable_content, max_bytes: ApiDirectUpload::PURPOSES.fetch(params[:purpose].to_s, ApiDirectUpload::MAX_BYTES))
      end

      private

      def curl_for(url, headers, filename)
        flags = headers.map { |name, value| "-H #{Shellwords.escape("#{name}: #{value}")}" }.join(" ")
        "curl --fail -X PUT --data-binary @#{Shellwords.escape(filename)} #{flags} #{Shellwords.escape(url)}"
      end
    end
  end
end
