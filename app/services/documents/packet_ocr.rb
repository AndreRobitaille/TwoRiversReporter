require "open3"

module Documents
  # A packet can have hundreds of selectable pages and a few scans with
  # nothing selectable except the city's section label and page number.
  class PacketOcr
    VERSION = "packet_text_v2"
    LIMITS = { rlimit_cpu: 60, rlimit_as: 1536.megabytes, rlimit_fsize: 32.megabytes }.freeze

    def initialize(path)
      @path = path
    end

    def supplement(pages)
      sparse = pages.each_index.select { |i| pages[i].scan(/\S+/).reject { |word| word.length > 250 }.join.length < 200 }
      return pages if sparse.empty?

      candidates = sparse & image_indexes
      return pages if candidates.empty?

      # Finish the whole selection before publishing or queuing a summary.
      # Reuse a single bounded raster, including on a multi-hundred-page PDF.
      result = pages.dup
      Dir.mktmpdir do |dir|
        candidates.each do |index|
          text = read_page(index + 1, File.join(dir, "scan"))
          original = pages[index]
          extra = text.lines.reject { |line| original.include?(line.strip) }.join.strip
          result[index] = [ original, extra ].reject(&:blank?).join("\n") if extra.present?
        end
      end
      result
    end

    private

    def image_indexes
      # Poppler lists each image (including tiled scans and stencils) on
      # its physical page. Ignore small decorative marks and digital blanks.
      run("pdfimages", "-list", @path).lines.filter_map do |line|
        page, _, _, width, height = line.split
        page.to_i - 1 if width.to_i * height.to_i >= 100_000
      end.uniq
    end

    def read_page(number, prefix)
      run("pdftoppm", "-f", number.to_s, "-l", number.to_s, "-singlefile",
        "-scale-to", "3100", "-gray", "-png", @path, prefix)
      run("tesseract", "#{prefix}.png", "stdout")
    end

    def run(command, *arguments)
      output, _, status = Open3.capture3({ "OMP_THREAD_LIMIT" => "1" }, command, *arguments, **LIMITS)
      raise "#{command} failed for mixed packet" unless status.success?
      output
    end
  end
end
