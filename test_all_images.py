#!/usr/bin/env python3
"""
Test All MNIST Images - Batch testing script
Tests all .mif files in the test_images directory and shows results.

Usage:
    python test_all_images.py --port COM3
"""

import os
import argparse
import time
from uart_image_sender import read_mif_file, send_image_uart

def test_all_images(port, test_dir="test_images", baud_rate=115200):
    """Test all .mif files in the test directory."""
    
    if not os.path.exists(test_dir):
        print(f"Error: Test directory {test_dir} not found!")
        return
    
    # Get all .mif files
    mif_files = [f for f in os.listdir(test_dir) if f.endswith('.mif')]
    mif_files.sort()  # Sort for consistent ordering
    
    if not mif_files:
        print(f"No .mif files found in {test_dir}")
        return
    
    print(f"Found {len(mif_files)} test images")
    print("=" * 50)
    
    correct = 0
    total = 0
    results = []
    
    for mif_file in mif_files:
        filepath = os.path.join(test_dir, mif_file)
        
        # Extract expected digit from filename
        expected = None
        if 'digit_' in mif_file:
            expected = int(mif_file.split('_')[1])
        
        print(f"\nTesting: {mif_file}")
        print(f"Expected digit: {expected}")
        
        # Read and send image
        pixels = read_mif_file(filepath)
        if pixels is None:
            print(f"Failed to read {mif_file}")
            continue
        
        result = send_image_uart(port, pixels, baud_rate, timeout=15) - 48
        
        if result is not None:
            total += 1
            if result == expected:
                correct += 1
                status = "CORRECT"
            else:
                status = "INCORRECT"
            
            print(f"Result: {result} - {status}")
            results.append({
                'file': mif_file,
                'expected': expected,
                'got': result,
                'correct': result == expected
            })
        else:
            print(f"No response from FPGA for {mif_file}")
        
        # Small delay between tests
        time.sleep(1)
    
    # Summary
    print("\n" + "=" * 50)
    print("SUMMARY")
    print("=" * 50)
    
    if total > 0:
        accuracy = (correct / total) * 100
        print(f"Accuracy: {correct}/{total} ({accuracy:.1f}%)")
        
        print("\nDetailed Results:")
        for result in results:
            status = "CORRECT" if result['correct'] else "INCORRECT"
            print(f"{status} {result['file']}: Expected {result['expected']}, Got {result['got']}")
    else:
        print("No successful tests completed")

def main():
    parser = argparse.ArgumentParser(description='Test all MNIST images on FPGA')
    parser.add_argument('--port', '-p', required=True, help='Serial port (e.g., COM3, /dev/ttyUSB0)')
    parser.add_argument('--test-dir', '-d', default='test_images', help='Directory containing .mif files')
    parser.add_argument('--baud', '-b', type=int, default=115200, help='Baud rate (default: 115200)')
    
    args = parser.parse_args()
    
    test_all_images(args.port, args.test_dir, args.baud)

if __name__ == "__main__":
    main()
