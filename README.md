# The Frankenstein Computer

**A modular RISC-V FPGA computer built from the hardware up.**

The Frankenstein Computer is an independent hardware/software co-design project that turns a custom RISC-V processor into a functioning computer. The long-term vision is to integrate interchangeable CPU microarchitectures, a lightweight operating system, peripherals, hardware accelerators (GPU and NPU), security experiments, and a custom FPGA motherboard.

## Project status

| Component | Status | Scope |
| --- | --- | --- |
| 2-way superscalar RV32I CPU | **Implemented / under verification** | In-order RTL processor |
| RV32I C cross-compilation | **Demonstrated in RTL simulation** | Startup assembly, linker script, GCC-built C program |
| Systolic array (NPU compute core) | **Prototype, passing random tests** | Output-stationary MAC grid, SystemVerilog testbench |
| SoC interconnect (Wishbone) | **Designing** | Bus bridge, decoder, arbiter, RAM and register slaves |
| FrankenDOS | **In development** | Boot firmware, UART console, shell, loadable applications |
| Tiny NPU + `lib_npu` | **In development** | INT8 GEMM accelerator, C driver and offload API |
| Basys 3 FPGA SoC | **Planned** | Physical memory, UART, clock/reset, board integration |
| Custom FPGA motherboard | **Planned** | KiCad PCB with FPGA mounted directly |
| Tiny GPU + `lib_gpu` | **Future idea** | Rendering, compute kernels, GPU runtime |
| OoO CPU / hardware security | **Future ideas** | Alternate CPU and controlled security experiments |

**Verified baseline:** A GCC-generated RV32I C program containing calls, stack operations, loops, and RAM writes completed in RTL simulation at one-cycle memory latency: **336 cycles**, with `RAM[0x1000] = 0x0000002d` (45). A two-cycle memory-latency run timed out; instruction/data-memory handshakes and pipeline stalls remain active debugging work. The existing CPU has also been taken through a SKY130 OpenLane physical-design flow, with **90.9 MHz reported post-route timing**; this is a tool result, **not a measurement of fabricated silicon**.

## Quick start

Requires the RISC-V GNU toolchain (RV32I), Icarus Verilog, and Python 3.

```bash
make prog PROG=hello      # compile 2-software/programs/hello.c -> build/hello.{elf,bin,hex}
make sim  PROG=hello      # run the CPU testbench on that program
make sim  PROG=hello LAT=2   # same, with 2-cycle memory latency
make npu                  # run the systolic array testbench
make regress              # latency sweep + NPU test
make clean
```

All generated files go to `build/` and are not committed.

## Repository organization

```text
Frankenstein-Computer/
├── 0-kicad/                         # KiCad motherboard design (future)
│   ├── billofmaterials/
│   ├── board_layout/
│   ├── fabrication/                 # Gerbers, BOM, assembly outputs (when ready)
│   └── schematics/
├── 1-verilog_src/                   # Synthesizable SystemVerilog
│   ├── riscv_cores/
│   │   ├── core_v1/                 # Existing 2-way in-order superscalar core
│   │   └── core_v2/                 # Future 2-way OoO core
│   ├── soc_top/                     # SoC top level and address map
│   ├── interconnect/                # Wishbone bridge, decoder, arbiter
│   ├── peripherals/                 # UART, GPIO, timer, video, etc.
│   ├── gpu_core/                    # Future graphics/compute accelerator
│   └── tiny_npu/                    # INT8 GEMM accelerator (systolic array)
├── 2-software/
│   ├── boot/                        # Startup assembly and linker scripts
│   ├── dos/                         # Kernel, shell, and drivers (FrankenDOS)
│   ├── lib_gpu/                     # Future GPU runtime and C API
│   ├── lib_npu/                     # NPU driver and offload API
│   ├── mini_libc/                   # Minimal freestanding C runtime
│   └── programs/                    # Applications, benchmarks, security tests
├── 3-verification/
│   ├── cpu/                         # Core testbenches and CPU regressions
│   ├── soc/                         # End-to-end memory/MMIO/boot tests
│   ├── peripherals/                 # UART and other peripheral tests
│   ├── accelerators/                # GPU/NPU tests
│   └── golden/                      # Small known-good images kept in the repo
├── 4-fpga/                          # Vivado projects, XDC constraints
├── 5-tools/
│   ├── image_builder/               # ELF/bin -> $readmemh images
│   ├── uart_loader/                 # Future executable transfer utility
│   └── scripts/                     # Reproducible build/run scripts
├── 6-docs/                          # Diagrams, memory map, design notes
│   ├── image_assets/
│   └── research_src/
├── .gitignore
├── Makefile
└── README.md
```

## 0 — PCB design (KiCad)

The eventual **Frankenstein motherboard** will be a custom PCB with a Xilinx/AMD FPGA soldered directly to the board, carrying the hardware needed to make the FPGA a standalone computer rather than a development-board-only demonstration.

**Proposed hardware:** FPGA power supplies and decoupling, oscillator/reset, configuration flash and JTAG, external RAM, UART/USB-UART, keyboard interface, VGA or HDMI output, storage, and expansion headers. A camera connector for NPU experiments may be added if useful.

**Design workflow:** Choose the FPGA **after** estimating the combined LUT/FF/BRAM/DSP requirements of the CPU and accelerators; plan FPGA I/O banks and pin assignments; design and review the schematic; route the board against the chosen stack-up and assembly capabilities; manufacture, assemble, and bring up subsystems individually.

**Status:** Planned. The Basys 3 will serve as the initial prototype before committing to a BGA FPGA PCB.

## 1 — Verilog / SystemVerilog RTL

The hardware foundation is an existing **two-way, in-order RV32I superscalar processor**. Its RTL includes pipelined instruction processing, dual-issue/dispatch control, hazard and forwarding logic, and branch prediction. The CPU is being integrated into a reusable SoC with a memory subsystem, address decoder, and memory-mapped peripherals.

**Architectural goals:**

- Keep CPU implementations interchangeable behind a stable memory/bus interface.
- Make instruction and data accesses work with realistic synchronous FPGA memories and variable response latency.
- Provide a consistent physical address map for boot ROM, RAM, peripheral registers, and accelerators.
- Extend the SoC with GPU, NPU, DMA, and potentially an out-of-order CPU without redesigning the software interface.

**Interconnect.** The SoC uses **Wishbone B4 classic** cycles on a shared bus. The core's data port maps almost directly onto Wishbone (request held until `ack`), so a thin bridge connects it to an address decoder, RAM, and memory-mapped peripherals. A fixed-priority or round-robin arbiter is added when the NPU's DMA engine becomes a second bus master. Instruction fetch (two instructions per cycle) is kept on a separate wide path at first; a fetch buffer or instruction cache is a later option.

**NPU.** `tiny_npu` is an **INT8 GEMM accelerator** built around an output-stationary systolic array (INT8 inputs, INT32 accumulators), with hardware skew buffers, a tiling controller for arbitrary matrix sizes, on-chip scratchpads, a DMA engine, and a requantize/ReLU output stage. It is programmed through memory-mapped registers; the CPU is left untouched.

The first milestone is **reliable memory-ready/stall behavior** in the existing processor before adding more hardware.

## 2 — Software

The software stack is written in **C and RISC-V assembly**, cross-compiled on a Mac with `-march=rv32i -mabi=ilp32` and a freestanding runtime. RV32I has no hardware multiply or divide, so `*` in C compiles to a libgcc routine; benchmarks account for this when comparing against the NPU.

| Folder | Purpose | Status |
| --- | --- | --- |
| `boot/` | Reset vector, stack setup, `.bss` clearing, jump to `main`, and the linker script that defines the SoC memory regions | Working for bare-metal tests |
| `dos/` | FrankenDOS: a lightweight DOS-like environment with a UART console, shell, and simple commands | In development |
| `mini_libc/` | Minimal freestanding C runtime | Needed, see below |
| `lib_npu/` | C driver and API for offloading work to the NPU | Planned alongside the NPU hardware |
| `lib_gpu/` | C runtime for the future GPU | Future idea |
| `programs/` | Test programs, benchmarks, applications | Growing |

**Boot (`boot/`).** Startup assembly, a linker script that places code, data, and stack in the SoC address map and keeps MMIO regions out of compiler-managed memory, and a boot sequence that ends in `main`. Halting uses `ebreak`.

**FrankenDOS (`dos/`).** A simple, bare-metal, DOS-style environment, not MS-DOS compatible. The initial version has a UART console and shell with commands like `help`, `echo`, `ver`, and `mem`. Later it may add RAM-loaded programs, a basic executable format or ELF loading, timers, and persistent storage. The first applications are cross-compiled on a Mac; an on-device editor or compiler is optional, later work.

**`mini_libc/`.** This is required rather than optional. With no standard C library, GCC still emits calls to `memcpy`, `memset`, and `memcmp`, and the missing M extension means multiplication and division need `libgcc` support. The folder holds those plus small utilities (string functions, a minimal `printf`-style formatter over UART, integer helpers).

**`lib_npu/`.** A CUDA-style programming model for a heterogeneous system, in plain C: the same source file contains code that runs on the CPU and calls that offload work to the accelerator. The API is intentionally small:

```c
npu_gemm(A, B, C, M, K, N, &cfg);  // C = requantize(A * B), INT8 in, INT8/INT32 out
npu_sync();                        // wait for completion
```

Underneath, these write the NPU's control registers (addresses, dimensions, strides, output config), start the job, and poll or wait for an interrupt. Example workloads include GEMM benchmarks at several sizes and a small MLP (MNIST-style), each checked against a CPU reference implementation.

**`lib_gpu/`.** A future C interface for a tiny GPU in the same style, with calls such as `gpuMalloc`, `gpuMemcpy`, `gpuLaunch`, `gpuSynchronize`, and `gpuFree`. Initial implementations could drive fixed-function operations or predefined compute kernels; no custom language or compiler is required to start.

**`programs/`.** Everything that runs on the machine:

- bring-up tests and benchmarks (IPC, memory, NPU versus CPU),
- applications such as a simple Snake game that runs on FrankenDOS,
- security experiments, such as stack-smashing and buffer-overflow tests, run in a controlled simulation on this CPU.

## 3 — Verification

A processor that passes one idealized testbench is not yet a reliable computer. **Verification is the bridge between apparently correct RTL and software that continues to work with real hardware timing.** Stalls, flushes, branches, memory side effects, and dual-issue replay must behave correctly even when memory or peripherals respond later than expected.

Verification priorities:

- Run directed RV32I instruction tests (including the `riscv-tests` `rv32ui` suite) and GCC-generated C programs.
- Check architectural register/memory results against expected outcomes; programs report PASS/FAIL to the testbench.
- Vary instruction- and data-memory latency, with random wait states, and verify each transaction is accepted exactly once.
- Exercise branches, jumps, function calls, loads/stores, byte enables, and pipeline flushes.
- Add SoC tests for boot, RAM, UART registers, address decoding, and DMA/accelerators.
- Check Wishbone protocol rules with a monitor: signals held stable until `ack`, no `ack` without a request, no unknowns during a cycle.
- Test the NPU with random matrices, odd sizes, and saturation cases against a software golden model.
- Maintain repeatable regressions (`make regress`) so hardware changes do not silently break software.

## 4 — FPGA implementation

The initial hardware target is the **Digilent Basys 3 (Artix-7)**, using **Vivado** to synthesize, implement, and generate the bitstream. The Basys 3 provides a way to test clock/reset, BRAM-backed memory, and physical UART communication before designing the custom PCB.

Planned progression:

1. Map the processor and memory controller into an FPGA top level.
2. Boot initialized firmware from FPGA memory and execute real compiled C code.
3. Add a memory-mapped UART and communicate with a Mac serial terminal.
4. Boot into a working FrankenDOS shell.
5. Add the NPU and run an INT8 workload on hardware.
6. Port the validated SoC to the custom motherboard, with its external memory and peripherals.

The eventual FPGA device must be selected from measured resource usage and bandwidth needs, not solely from the current Basys 3 design.

## 5 — Toolchain and development utilities

| Tool | Role |
| --- | --- |
| **SystemVerilog** | CPU, memory, peripheral, and accelerator RTL |
| **Icarus Verilog (`iverilog` / `vvp`)** | RTL simulation and C-program execution tests |
| **RISC-V GNU cross-toolchain** | Compile C and assembly to RV32I machine code |
| **GNU linker + linker scripts** | Place code/data into the SoC address map |
| **`objcopy` / `objdump`** | Extract binary images and inspect machine code |
| **Python image conversion** | Generate `$readmemh` images from linked binaries |
| **GNU Make** | One-command build, simulate, and regression flow |
| **OpenLane (SKY130)** | Physical-design experiments and timing reports |
| **Vivado + XDC constraints** | FPGA synthesis, implementation, timing, and bitstream |
| **KiCad** | Future motherboard schematic and PCB layout |
| **Mac serial terminal** | UART communication with running firmware |

## Development priorities

**Now:** Fix variable-latency memory behavior → add the Wishbone bridge, RAM, and UART → boot a C-based FrankenDOS shell → bring up the NPU over memory-mapped registers.

**Next:** NPU DMA and tiling → INT8 MLP demo with CPU-versus-NPU benchmarks → Basys 3 bring-up.

**Later:** Security experiments, tiny GPU and `lib_gpu`, custom FPGA motherboard, and an interchangeable two-way OoO CPU. These are exploratory directions, not promised deliverables.

## Project independence

This is a personal, independently developed project. Development should remain separate from employer systems, confidential information, work products, and intellectual property.

## References

List relevant articles, docs, research papers, and videos here in IEEE format.

---

*The Frankenstein Computer: taking a processor that works in simulation and making it into a real computer.*