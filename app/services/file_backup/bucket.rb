require "aws-sdk-s3"

class FileBackup
  # The S3-compatible bucket that holds the copies. Everything lives under PREFIX: the same
  # bucket also receives the database backups, which this class must never list nor erase.
  class Bucket
    PREFIX = "my-semisto-files/".freeze

    def self.from_env
      new(name: ENV.fetch("BACKUP_S3_BUCKET"), client: Aws::S3::Client.new(
        endpoint: ENV.fetch("BACKUP_S3_ENDPOINT"),
        region: ENV.fetch("BACKUP_S3_REGION", "us-east-1"),
        access_key_id: ENV.fetch("BACKUP_S3_ACCESS_KEY_ID"),
        secret_access_key: ENV.fetch("BACKUP_S3_SECRET_ACCESS_KEY"),
        force_path_style: true,
        # Most S3-compatible stores refuse the trailer checksums the SDK adds by default.
        request_checksum_calculation: "when_required",
        response_checksum_validation: "when_required"
      ))
    end

    def initialize(name:, client:)
      @name = name
      @client = client
    end

    # { key => size in bytes } of every copy.
    def sizes
      @client.list_objects_v2(bucket: @name, prefix: PREFIX).each_with_object({}) do |page, sizes|
        page.contents.each { |object| sizes[object.key.delete_prefix(PREFIX)] = object.size }
      end
    end

    def upload(key, path)
      Aws::S3::TransferManager.new(client: @client).upload_file(path, bucket: @name, key: PREFIX + key)
    end

    def download(key, path)
      @client.get_object(bucket: @name, key: PREFIX + key, response_target: path)
    end

    def delete(key)
      @client.delete_object(bucket: @name, key: PREFIX + key)
    end
  end
end
