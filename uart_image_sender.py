#!/usr/bin/env python3
"""
UART Image Sender for MNIST Classifier FPGA
Converts .mif test images and sends them over UART to the FPGA board.

Usage:
    python uart_image_sender.py --port COM3 --image test_images/digit_0_sample_0.mif

Requirements:
    pip install pyserial
"""

import serial
import argparse
import time
import os

def read_mif_file(mif_filepath):
    """
    Read a .mif file and convert hex values to bytes.
    Each line should contain a 2-digit hex value (00-FF).
    """
    pixels = []
    
    try:
        with open(mif_filepath, 'r') as f:
            for line_num, line in enumerate(f, 1):
                line = line.strip()
                if not line:  # Skip empty lines
                    continue
                    
                try:
                    # Convert hex string to integer (0-255)
                    pixel_value = int(line, 16)
                    if 0 <= pixel_value <= 255:
                        pixels.append(pixel_value)
                    else:
                        print(f"Warning: Invalid pixel value {pixel_value} on line {line_num}")
                except ValueError:
                    print(f"Warning: Could not parse '{line}' on line {line_num}")
                    
    except FileNotFoundError:
        print(f"Error: File {mif_filepath} not found!")
        return None
    except Exception as e:
        print(f"Error reading file: {e}")
        return None
    
    if len(pixels) != 784:
        print(f"Warning: Expected 784 pixels, got {len(pixels)}")
        if len(pixels) < 784:
            # Pad with zeros if needed
            pixels.extend([0] * (784 - len(pixels)))
        else:
            # Truncate if too many
            pixels = pixels[:784]
    
    return pixels

def send_image_uart(port, pixels, baud_rate=115200, timeout=10):
    """
    Send 784 pixel bytes over UART and receive the classification result.
    """
    try:
        # Open serial port
        ser = serial.Serial(port, baud_rate, timeout=timeout)
        print(f"Connected to {port} at {baud_rate} baud")
        
        # Wait for board to initialize
        time.sleep(2)
        
        # Send 784 bytes
        print("Sending 784 pixels...")
        for i, pixel in enumerate(pixels):
            ser.write(bytes([pixel]))
            if (i + 1) % 100 == 0:  # Progress indicator
                print(f"Sent {i + 1}/784 pixels")
            time.sleep(0.001)  # Small delay between bytes
        
        print("All pixels sent! Waiting for classification result...")
        
        # Wait for response
        start_time = time.time()
        while time.time() - start_time < timeout:
            if ser.in_waiting > 0:
                response = ser.read(1)
                if response:
                    result = ord(response)
                    print(f"FPGA Classification Result: {result}")
                    break
            time.sleep(0.1)
        else:
            print("Timeout waiting for response from FPGA")
        
        ser.close()
        return result if 'result' in locals() else None
        
    except serial.SerialException as e:
        print(f"Serial communication error: {e}")
        return None
    except Exception as e:
        print(f"Unexpected error: {e}")
        return None

def list_available_ports():
    """List available serial ports."""
    import serial.tools.list_ports
    ports = serial.tools.list_ports.comports()
    if ports:
        print("Available serial ports:")
        for port in ports:
            print(f"  {port.device} - {port.description}")
    else:
        print("No serial ports found")

def main():
    parser = argparse.ArgumentParser(description='Send MNIST test images to FPGA over UART')
    parser.add_argument('--port', '-p', required=True, help='Serial port (e.g., COM3, /dev/ttyUSB0)')
    parser.add_argument('--image', '-i', required=True, help='Path to .mif image file')
    parser.add_argument('--baud', '-b', type=int, default=115200, help='Baud rate (default: 115200)')
    parser.add_argument('--list-ports', action='store_true', help='List available serial ports')
    
    args = parser.parse_args()
    
    if args.list_ports:
        list_available_ports()
        return
    
    # Check if image file exists
    if not os.path.exists(args.image):
        print(f"Error: Image file {args.image} not found!")
        return
    
    # Read the .mif file
    print(f"Reading image file: {args.image}")
    pixels = read_mif_file(args.image)
    if pixels is None:
        return
    
    print(f"Successfully read {len(pixels)} pixels")
    
    # Send over UART
    result = send_image_uart(args.port, pixels, args.baud) - 48
    
    if result is not None:
        # Extract expected digit from filename
        filename = os.path.basename(args.image)
        if 'digit_' in filename:
            expected = filename.split('_')[1]
            print(f"Expected: {expected}, Got: {result}")
            if str(result) == expected:
                print("CORRECT classification!")
            else:
                print("INCORRECT classification")

if __name__ == "__main__":
    main()
