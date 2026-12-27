defmodule Hyper.E2e.OomProbeTest do
  use ExUnit.Case, async: false
  import Hyper.E2e
  @moduletag :oom_probe
  @moduletag timeout: :infinity
  @image "public.ecr.aws/docker/library/alpine:3.19"
  @lru "/sys/kernel/mm/lru_gen"

  defp bomb(chunk), do: ~s|awk 'BEGIN { while (1) a[i++] = sprintf("%#{chunk}s", "") }'; echo $?|

  defp hog(mib),
    do: ~s|awk 'BEGIN { for (i = 0; i < #{mib}; i++) a[i] = sprintf("%1048576s", ""); system("cat /root/fill /root/fill /root/fill > /dev/null") }'; echo $?|

  defp steps("small"), do: [bomb: bomb(65_536)]
  defp steps("big"), do: [bomb: bomb(16_777_216)]
  defp steps("healthy_on"), do: healthy()
  defp steps("healthy_off"), do: [{:off, "echo n > #{@lru}/enabled; echo 0 > #{@lru}/min_ttl_ms"} | healthy()]

  defp healthy do
    [
      write: "dd if=/dev/zero of=/root/fill bs=1M count=300 conv=fsync 2>/dev/null; echo $?",
      reread: "cat /root/fill /root/fill /root/fill > /dev/null; echo $?",
      hog40: hog(40),
      hog60: hog(60),
      hog75: hog(75),
      forks: "i=0; while [ $i -lt 300 ]; do /bin/ls -lR /etc > /dev/null; i=$((i+1)); done; echo $?"
    ]
  end

  defp sh(vm, cmd, t \\ :timer.minutes(4)), do: Hyper.exec(vm, ["/bin/sh", "-c", cmd], timeout: t)

  defp brief({:ok, %{exit_code: c, stdout: o, stderr: e}}), do: "#{c}/#{String.trim(o)}/#{String.trim(String.slice(e, 0, 80))}"
  defp brief(other), do: inspect(other)

  test "probe" do
    name = System.fetch_env!("PROBE_BOMB")
    {:ok, img_id} = Hyper.Img.OciLoader.load(@image)

    for i <- 1..String.to_integer(System.fetch_env!("PROBE_N")) do
      {:ok, vm} = Hyper.create_vm(%Hyper.Vm.Spec{img_id: img_id, type: :micro})
      {:ok, _} = await_exec(vm, ["/bin/true"], :timer.minutes(3))
      cfg = brief(sh(vm, "cat #{@lru}/enabled #{@lru}/min_ttl_ms | tr '\\n' ' '; uname -r; free -m | awk 'NR==2{print $2, $7}'"))
      IO.puts("PROBE #{name} #{i} cfg #{inspect(cfg)}")
      pre = if name in ["small", "big"], do: [write: healthy()[:write]], else: []

      for {step, cmd} <- pre ++ steps(name) do
        t0 = System.monotonic_time(:millisecond)
        r = sh(vm, cmd)
        ms = System.monotonic_time(:millisecond) - t0
        st = sh(vm, "grep -E '^(workingset_refault_file|oom_kill) ' /proc/vmstat | tr '\\n' ' '", 20_000)
        IO.puts("PROBE #{name} #{i} #{step} #{ms}ms [#{brief(r)}] #{brief(st)}")
      end

      Hyper.Node.stop_image_vm(vm)
    end
  end
end
