# MNIST Digit Classifier on an FPGA

A small neural-network accelerator written in Verilog/SystemVerilog that classifies
handwritten MNIST digits on a **Digilent Basys 3** (Xilinx Artix-7 `xc7a35tcpg236-1`).
A PC sends a 28×28 grayscale image over the board's USB-UART, the FPGA runs a 784-32-10
integer MLP using parallel multiply-accumulate (MAC) units, and sends the predicted digit back as an ASCII character.

Individual project for *Computer Architecture for AI* (DA-408), IIT Roorkee, Sep–Oct 2025.

## Results

| | |
|---|---|
| On the Basys 3 (20 sample images, 2 per digit) | **19 / 20 correct (95%)**: see [`results/hardware_test_log.txt`](results/hardware_test_log.txt) |
| Same int8 model in software, full MNIST test split (10,000 images) | **90.40%** (float32 model before quantisation: 91.04%) |
| Clock | 100 MHz, all timing constraints met (WNS +0.445 ns, WHS +0.037 ns) |
| Resources (placed) | 5,089 LUTs (24.5%), 8,440 FFs (20.3%), 34 BRAM tiles (68%), 32 DSP48E1 (35.6%) |
| Power (Vivado estimate) | 0.183 W on-chip (0.109 W dynamic, 0.074 W static) |

Tool: Vivado 2025.1, default synthesis and implementation strategies, `MAC_UNITS = 8`.

The one miss on the board (`digit_5_sample_0` → 6) is also a miss in the bit-exact software
reference ([`model/reference_inference.py`](model/reference_inference.py)). The hardware
therefore matches the quantised model exactly on all 20 images. The error comes from the
model, not the RTL.

## Architecture

```mermaid
flowchart LR
    PC["PC<br/>host/test_all_images.py"] -- "784 bytes, 115200 8N1" --> RX
    subgraph FPGA["Basys 3 / Artix-7 @ 100 MHz"]
        RX["uart.v<br/>RX FSM"] --> DRV["driver.v<br/>control FSM +<br/>784-byte image buffer"]
        DRV -- enable --> MODEL
        subgraph MODEL["model.v"]
            W[("BRAM<br/>w1 b1 w2 b2<br/>(int8, .mif)")] --> MAC["8 × mac.v<br/>a·b + c"]
            MAC --> H["hidden[32]<br/>ReLU"]
            H --> MAC
            MAC --> O["scores[10]"]
        end
        MODEL -- "scores, done" --> DRV
        DRV -- "argmax → '0'..'9'" --> TX["uart.v<br/>TX FSM"]
        DRV --> LED["LEDs: state,<br/>busy, digit"]
    end
    TX -- "1 ASCII byte" --> PC
```

**Network.** 784 → 32 (ReLU) → 10, trained in PyTorch, then quantised to int8 weights and biases
(`round(w × 127)`, clamped to [−128, 127]). Inference is integer-only: uint8 pixels (0–255) times
int8 weights, accumulated in int32, with the prediction taken as the argmax of the 10 output scores. No
rescaling is done between layers; the biases use the same ×127 scale as the weights. The software
evaluation of exactly this integer model gives the 90.40% figure above.

**`rtl/model.v`.** A parameterised layer engine (sizes, bit widths and `MAC_UNITS` are all parameters).
It computes `MAC_UNITS` neurons at a time. For each group, it streams the previous layer's
activations one per step into all MAC units, while each unit reads its own weight from block RAM.
The bias is injected as the initial accumulator value. Results are written back with ReLU for the hidden layer, and the same
units are then reused for the output layer. Weights live in `(* ram_style = "block" *)` arrays
initialised with `$readmemh` from `weights/*.mif`. Parameter combinations that could overflow are
rejected at elaboration time.

**`rtl/mac.v`.** A two-stage registered `out = a·b + c` (32-bit × 8-bit + 32-bit), with
`use_dsp = "yes"`. The 32-bit operand is wider than the DSP48E1's 25×18 multiplier, so a logical
MAC does not map to a single DSP slice; the design uses 32 DSPs in total.

**`rtl/uart.v`.** 8N1 UART receiver and transmitter state machines with valid/ready handshakes
(`CLOCK_FREQ / BAUD_RATE` divider, default 100 MHz / 115200).

**`rtl/driver.v`** (top level). `IDLE → RECEIVE_IMAGE` (784 bytes) `→ PROCESS` (run the model, then
a sequential argmax over the 10 scores) `→ SEND_RESULT` (ASCII `'0' + digit`) `→ IDLE`.

### Basys 3 pin-out ([`constraints/basys3_constraints.xdc`](constraints/basys3_constraints.xdc))

| Signal | Pin | Board |
|---|---|---|
| `clk` | W5 | 100 MHz oscillator |
| `reset` | U18 | BTNC (centre button) |
| `uart_rx` / `uart_tx` | B18 / A18 | USB-UART (the same micro-USB cable used for programming) |
| `debug_state[3:0]` | U16, E19, U19, V19 | LD0–LD3: FSM state (0 idle, 1 receiving, 2 inference, 3 sending) |
| `model_busy` | W18 | LD4 |
| `predicted_digit[3:0]` | U15, U14, V14, V13 | LD5–LD8: last prediction in binary |

## Repository layout

```
rtl/            driver.v (top), model.v, mac.v, uart.v
sim/            tb_mnist_classifier.sv (end-to-end over UART), tb_mac_unit.sv, tb_uart.sv
constraints/    basys3_constraints.xdc
vivado/         create_project.tcl: recreates the project and optionally builds the bitstream
model/          model_and_data.ipynb: train, quantise, export .mif files
                reference_inference.py: bit-exact software model of the hardware (stdlib only)
weights/        w1/b1/w2/b2 .mif (loaded by the RTL) and .csv (human-readable): the exact
                weights in the tested bitstream
test_images/    20 MNIST test images as .mif (784 hex bytes each, row-major)
host/           uart_image_sender.py (one image), test_all_images.py (all 20 + accuracy)
results/        hardware_test_log.txt: output of test_all_images.py on the board
```

Build products (project directory, bitstream, reports, simulation databases) and the MNIST download are
not committed. Every one of them is regenerated by the steps below.

## Reproducing the results

You will need:

- A Digilent **Basys 3** and a micro-USB cable.
- **Vivado** (built with 2025.1; any recent version with Artix-7 support should work).
  The Basys 3 board files are optional.
- **Python 3.10+**. Install the dependencies with `pip install -r requirements.txt`. Only the host scripts and
  the notebook need packages. The reference model needs none.

All commands are run from the repository root.

### 1. (Optional) Retrain and export the model

```bash
cd model && jupyter notebook model_and_data.ipynb
```

The notebook downloads MNIST into `data/`, trains the float model, quantises it, reports both
accuracies, and writes `weights/*.mif` and `test_images/*.mif`. Training is not seeded, so a retrain gives
slightly different weights and accuracy. **To reproduce the numbers above exactly, skip this step
and use the committed `weights/`.**

### 2. Check what the hardware should output

```bash
python3 model/reference_inference.py                             # 20 sample images → 19/20
python3 model/reference_inference.py --mnist-dir data/MNIST/raw  # full test split → 90.40% (needs step 1's download)
```

This replays the exact integer arithmetic of the RTL, so it is the golden reference for the board.

### 3. Simulate (optional)

```bash
vivado -mode batch -source vivado/create_project.tcl
vivado build/mnist_fpga/mnist_fpga.xpr
```

In the GUI, use *Run Simulation → Run Behavioral Simulation*. The testbench `tb_mnist_classifier`
sends all 20 test images through a second UART instance (run at 25 Mbaud to keep simulation short),
prints `Expected digit / Predicted digit` for each image, and finishes by itself. `tb_mac_unit` and `tb_uart`
test the MAC and UART modules on their own; to run one, set it as the simulation top.

### 4. Build the bitstream

```bash
vivado -mode batch -source vivado/create_project.tcl -tclargs --build
```

This runs synthesis, implementation and `write_bitstream`, producing
`build/mnist_fpga/mnist_fpga.runs/impl_1/driver.bit`. Utilisation, timing and power reports are written to
`build/reports/` and can be compared with the table above.

### 5. Program the board and test

1. Connect the Basys 3, power it on, and program it: open the hardware manager, choose *Open Target → Auto Connect*, then *Program Device* with
   `driver.bit`.
2. Press **BTNC** once to reset. LD0–LD3 should be off (idle).
3. Find the board's serial port. It is the second of the two FTDI interfaces, e.g. `COM9` on Windows or
   `/dev/ttyUSB1` on Linux. `python3 host/uart_image_sender.py --list-ports -p x -i x` lists the ports.
4. Run all 20 images:

   ```bash
   python3 host/test_all_images.py --port /dev/ttyUSB1
   ```

   or a single image:

   ```bash
   python3 host/uart_image_sender.py --port /dev/ttyUSB1 --image test_images/digit_7_sample_0.mif
   ```

The expected output is `Accuracy: 19/20 (95.0%)`, with the same per-image results as
[`results/hardware_test_log.txt`](results/hardware_test_log.txt). Each image takes about 1 s,
because the host script paces bytes 1 ms apart.

## Configuration

The parameters at the top of `rtl/driver.v` set `BAUD_RATE`, the layer sizes, the bit widths and
`MAC_UNITS`. Fewer MAC units use fewer DSPs and make inference slower. If you change the network shape, retrain and
re-export the weights, and keep `HIDDEN_SIZE`/`OUTPUT_SIZE` consistent with the notebook. If you change
`BAUD_RATE`, pass the same value to the host scripts with `--baud`.

## License

[MIT](LICENSE)
