# Turns a Word file (.docx) into a PDF with LibreOffice, headless.
#
# The document comes from a person, so LibreOffice runs closed in: a throwaway profile that
# refuses macros and linked content (a linked picture could otherwise read a file of the server
# or call a private address), none of the app's environment variables, a deadline, and the whole
# process group killed when it is missed (`soffice` is a launcher, the work is in its child).
class OfficeToPdf
  class Failure < StandardError; end

  COMMAND = "soffice".freeze
  TIMEOUT = 2.minutes
  PROFILE = <<~XML.freeze
    <?xml version="1.0" encoding="UTF-8"?>
    <oor:items xmlns:oor="http://openoffice.org/2001/registry" xmlns:xs="http://www.w3.org/2001/XMLSchema" xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance">
    <item oor:path="/org.openoffice.Office.Common/Security/Scripting"><prop oor:name="BlockUntrustedRefererLinks" oor:op="fuse"><value>true</value></prop></item>
    <item oor:path="/org.openoffice.Office.Common/Security/Scripting"><prop oor:name="DisableMacrosExecution" oor:op="fuse"><value>true</value></prop></item>
    <item oor:path="/org.openoffice.Office.Common/Security/Scripting"><prop oor:name="DisableActiveContent" oor:op="fuse"><value>true</value></prop></item>
    <item oor:path="/org.openoffice.Office.Writer/Content/Update"><prop oor:name="Link" oor:op="fuse"><value>0</value></prop></item>
    </oor:items>
  XML

  def self.available? = ENV["PATH"].to_s.split(File::PATH_SEPARATOR).any? { |dir| File.executable?(File.join(dir, COMMAND)) }

  # The PDF's bytes for the .docx at `path`. Raises Failure when nothing readable comes out.
  def self.convert(path, timeout: TIMEOUT)
    Dir.mktmpdir("office-to-pdf") do |dir|
      FileUtils.cp(path, File.join(dir, "source.docx"))
      FileUtils.mkdir_p(File.join(dir, "profile/user"))
      File.write(File.join(dir, "profile/user/registrymodifications.xcu"), PROFILE)
      run(dir, timeout)

      pdf = File.join(dir, "source.pdf")
      raise Failure, "no PDF written: #{log(dir)}" unless File.exist?(pdf)

      bytes = File.binread(pdf)
      raise Failure, "not a PDF" unless bytes.start_with?("%PDF-")

      bytes
    end
  end

  def self.run(dir, timeout)
    env = { "PATH" => ENV["PATH"], "HOME" => dir, "TMPDIR" => dir, "LANG" => "C.UTF-8" }
    pid = Process.spawn(env, COMMAND, "-env:UserInstallation=file://#{dir}/profile", "--headless", "--norestore",
                        "--infilter=MS Word 2007 XML", "--convert-to", "pdf:writer_pdf_Export", "--outdir", dir, File.join(dir, "source.docx"),
                        unsetenv_others: true, pgroup: true, in: File::NULL, %i[out err] => File.join(dir, "log"))
    status = wait(pid, timeout)
    raise Failure, "exit #{status.exitstatus}: #{log(dir)}" unless status.success?
  rescue Errno::ENOENT
    raise Failure, "LibreOffice is not installed"
  end

  def self.wait(pid, timeout)
    Timeout.timeout(timeout.to_f) { Process.wait2(pid).last }
  rescue Timeout::Error
    Process.kill("KILL", -pid)
    Process.wait(pid)
    raise Failure, "still running after #{timeout.to_i} s"
  end

  def self.log(dir) = File.read(File.join(dir, "log")).scrub.strip.truncate(300)

  private_class_method :run, :wait, :log
end
