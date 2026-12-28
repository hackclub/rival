require "test_helper"

# Variants are made on first view, so nothing else in the suite runs the image
# library. This does, so a missing dependency fails here and not in production.
class ImageVariantsTest < ActiveSupport::TestCase
  test "shop item and project cover variants process to webp within their limits" do
    item = ShopItem.create!(name: "Pi", description: "A computer.", price: 4, category: "hardware",
                            image: cover)
    project = projects(:knight_rider)
    project.screenshot.attach(cover)

    { item.image => { card: 640 }, project.screenshot => { card: 800, hero: 1600 } }.each do |attachment, variants|
      variants.each do |name, limit|
        variant = attachment.variant(name).processed
        assert_equal "image/webp", variant.image.blob.content_type, "#{name} variant"
        variant.image.blob.open do |file|
          width, height = Vips::Image.new_from_file(file.path).then { [ it.width, it.height ] }
          assert width <= limit && height <= limit, "#{name} variant is #{width}x#{height}"
        end
      end
    end
  end

  private

  def cover = { io: file_fixture("cover.png").open, filename: "cover.png", content_type: "image/png" }
end

class StorageConfigTest < ActiveSupport::TestCase
  test "the R2 service is built from the environment" do
    env = { "R2_ACCOUNT_ID" => "acct123", "R2_ACCESS_KEY_ID" => "key", "R2_SECRET_ACCESS_KEY" => "secret", "R2_BUCKET" => "rival-uploads" }
    config = with_env(env) { ActiveSupport::ConfigurationFile.parse(Rails.root.join("config/storage.yml"))["cloudflare"] }

    assert_equal "https://acct123.r2.cloudflarestorage.com", config["endpoint"]
    assert_equal [ "S3", "rival-uploads", "auto" ], config.values_at("service", "bucket", "region")
  end

  private

  def with_env(values)
    saved = values.keys.to_h { [ it, ENV[it] ] }
    ENV.update(values)
    yield
  ensure
    saved.each { |key, value| value.nil? ? ENV.delete(key) : ENV[key] = value }
  end
end
