defmodule Hyper.E2e.OomProbeTest do
  use ExUnit.Case, async: false
  import Hyper.E2e
  @moduletag :oom_probe
  @moduletag timeout: :infinity
  @image "public.ecr.aws/docker/library/alpine:3.19"
  @lru "/sys/kernel/mm/lru_gen"
  @write "dd if=/dev/zero of=/root/fill bs=1M count=300 conv=fsync 2>/dev/null; echo $?"
  @protect "for p in $(pidof hyper-init); do echo -1000 > /proc/$p/oom_score_adj; done; for p in $(pidof hyper-init); do cat /proc/$p/oom_score_adj; done | tr '\\n' ' '"

  defp set(on, ttl), do: "echo #{ttl} > #{@lru}/min_ttl_ms; echo #{on} > #{@lru}/enabled; "
  defp setup_cmd("off"), do: set("n", 0)
  defp setup_cmd("off_protect"), do: set("n", 0) <> @protect
  defp setup_cmd("ttl0"), do: set("y", 0)
  defp setup_cmd("ttl100"), do: set("y", 100)
  defp setup_cmd("ttl250"), do: set("y", 250)

  @steps [
    write: @write,
    rewrite: @write,
    hog75:
      ~S|awk 'BEGIN { for (i = 0; i < 75; i++) a[i] = sprintf("%1048576s", ""); system("cat /root/fill /root/fill /root/fill > /dev/null") }'; echo $?|,
    bomb: ~S|awk 'BEGIN { while (1) a[i++] = sprintf("%65536s", "") }'; echo $?|
  ]

  defp sh(vm, cmd, t \\ :timer.minutes(1)),
    do: Hyper.exec(vm, ["/bin/sh", "-c", "echo 0 > /proc/self/oom_score_adj; " <> cmd], timeout: t)

  defp brief({:ok, %{exit_code: c, stdout: o, stderr: e}}), do: "#{c}/#{String.trim(o)}/#{String.trim(String.slice(e, 0, 80))}"
  defp brief(other), do: inspect(other)

  test "probe" do
    name = System.fetch_env!("PROBE_BOMB")
    {:ok, img_id} = Hyper.Img.OciLoader.load(@image)

    for i <- 1..String.to_integer(System.fetch_env!("PROBE_N")) do
      {:ok, vm} = Hyper.create_vm(%Hyper.Vm.Spec{img_id: img_id, type: :micro})
      {:ok, %{stdout: boot}} = await_exec(vm, ["/bin/cat", "/proc/sys/kernel/random/boot_id"], :timer.minutes(3))
      cfg = brief(sh(vm, setup_cmd(name) <> "; cat #{@lru}/enabled #{@lru}/min_ttl_ms | tr '\\n' ' '"))
      IO.puts("PROBE #{name} #{i} cfg #{inspect(cfg)}")

      for {step, cmd} <- @steps do
        t0 = System.monotonic_time(:millisecond)
        r = sh(vm, cmd)
        ms = System.monotonic_time(:millisecond) - t0
        st = sh(vm, "grep -E '^(workingset_refault_file|oom_kill) ' /proc/vmstat | tr '\\n' ' '", 20_000)
        IO.puts("PROBE #{name} #{i} #{step} #{ms}ms [#{brief(r)}] #{brief(st)}")
      end

      after_ =
        case await_exec(vm, ["/bin/cat", "/proc/sys/kernel/random/boot_id"], 45_000) do
          {:ok, %{stdout: ^boot}} -> "same_boot"
          {:ok, _} -> "rebooted"
          other -> "lost:" <> inspect(other)
        end

      killed = brief(sh(vm, "dmesg | grep -oE 'Killed process [0-9]+ \\([^)]*\\)' | sed 's/[0-9]* //' | sort | uniq -c | tr '\\n' ' '", 20_000))
      IO.puts("PROBE #{name} #{i} after 0ms [#{after_}] #{killed}")
      Hyper.Node.stop_image_vm(vm)
    end
  end
end
