section .data
    msg1         db "Enter first number: ", 0
    len1         equ $ - msg1
    msg2         db "Enter operator (+-*/): ", 0
    len2         equ $ - msg2
    msg3         db "Enter second number: ", 0
    len3         equ $ - msg3
    msg_res      db "Result: ", 0
    len_res      equ $ - msg_res
    msg_div_zero db "Error: Division by zero", 10, 0
    len_err      equ $ - msg_div_zero
    msg_overflow db "Error: Number too large (overflow)", 10, 0
    len_overflow equ $ - msg_overflow
    newline      db 10, 0
    blankline    db 10, 10, 10
    len_blank    equ $ - blankline
    dot          db "."
    minus        db "-"
    scale_factor dd 1000
    ten          dd 10

section .bss
    num_buf      resb 32
    op_buf       resb 4
    result_val   resd 2    ; 64-bit result (2 dwords)
    integer_buf  resb 32
    fraction_buf resb 32
    first_num_set resb 1
    is_negative  resb 1
    temp_high    resd 1    ; For temporary calculations
    temp_low     resd 1
    divisor      resd 1    ; Store divisor here

section .text
    global _start

_start:
.calc_loop:
    mov byte [first_num_set], 0
    mov eax, 4
    mov ebx, 1
    mov ecx, blankline
    mov edx, len_blank
    int 0x80

    call read_and_parse_number
    mov [result_val], eax   ; Store first number temporarily
    mov [result_val+4], edx ; Store high bits of first number

    mov byte [first_num_set], 1

    mov eax, 4
    mov ebx, 1
    mov ecx, msg2
    mov edx, len2
    int 0x80
    mov eax, 3
    mov ebx, 0
    mov ecx, op_buf
    mov edx, 4
    int 0x80
    movzx ecx, byte [op_buf]  ; Zero-extend to avoid garbage in upper bits
    
    push ecx ; Save operator
    
    call read_and_parse_number
    
    ; Store second number in divisor variable for division operation
    mov [divisor], eax
    
    pop ecx ; Restore operator to cl
    mov ebx, eax ; ebx = num2 low
    mov esi, edx ; esi = num2 high
    mov eax, [result_val]   ; eax = num1 low
    mov edx, [result_val+4] ; edx = num1 high
    
    cmp cl, '+'
    je .do_add
    cmp cl, '-'
    je .do_sub
    cmp cl, '*'
    je .do_mul
    cmp cl, '/'
    je .do_div
    jmp .calc_loop

.do_add:
    ; 64-bit addition: EDX:EAX + ESI:EBX
    add eax, ebx    ; Add low bits
    adc edx, esi    ; Add high bits with carry
    jo .overflow    ; Check for overflow
    jmp .print_result

.do_sub:
    ; 64-bit subtraction: EDX:EAX - ESI:EBX
    sub eax, ebx    ; Subtract low bits
    sbb edx, esi    ; Subtract high bits with borrow
    jo .overflow    ; Check for overflow
    jmp .print_result

.do_mul:
    ; Save original values for safety
    push eax
    push ebx
    push edx
    push esi
    
    ; Check for potential overflow
    or edx, esi     ; Check if either high dword is non-zero
    jnz .complex_mul
    
    ; Simple 32-bit multiplication
    mov eax, [result_val]   ; Get first number
    imul dword [divisor]    ; Multiply by second number
    
    ; Now divide by scale factor to adjust decimal place
    push edx               ; Save high part
    push eax               ; Save low part
    mov ebx, [scale_factor]
    pop eax                ; Restore low part
    pop edx                ; Restore high part
    
    ; Perform the division
    div ebx
    
    ; Cleanup and return
    pop esi
    pop edx
    pop ebx
    pop ecx                ; Balance stack, discard value
    jmp .print_result
    
.complex_mul:
    ; Handle potential overflow with more careful approach
    pop esi
    pop edx
    pop ebx
    pop eax
    
    ; Check if numbers are too large to multiply
    cmp edx, 0
    jne .overflow
    cmp esi, 0
    jne .overflow
    
    ; Use IMUL for signed multiplication
    imul ebx
    
    ; Scale down by division
    push edx
    push eax
    mov ebx, [scale_factor]
    pop eax
    pop edx
    
    ; Check if the high bits will cause issues
    test edx, edx
    jnz .overflow
    
    ; Perform the division
    cdq                     ; Sign extend EAX into EDX
    idiv ebx
    jmp .print_result

.do_div:
    ; Check for division by zero
    cmp dword [divisor], 0
    je .div_zero
    
    ; Save original values
    push eax
    push edx
    
    ; Prepare for division (multiply by scale factor)
    mov ebx, [scale_factor]
    mul ebx                 ; EDX:EAX = EAX * scale_factor
    
    ; Get divisor ready
    mov ebx, [divisor]
    
    ; Do the division
    div ebx                 ; EAX = quotient, EDX = remainder
    
    ; Restore stack balance
    add esp, 8             ; Remove pushed values
    jmp .print_result

.div_zero:
    mov eax, 4
    mov ebx, 1
    mov ecx, msg_div_zero
    mov edx, len_err
    int 0x80
    jmp .safe_loop

.overflow:
    mov eax, 4
    mov ebx, 1
    mov ecx, msg_overflow
    mov edx, len_overflow
    int 0x80
    jmp .safe_loop

.print_result:
    mov [result_val], eax
    mov [result_val+4], edx
    mov eax, 4
    mov ebx, 1
    mov ecx, msg_res
    mov edx, len_res
    int 0x80
    call print_fixed_point
    
    ; Print a newline before the next calculation
    mov eax, 4
    mov ebx, 1
    mov ecx, newline
    mov edx, 1
    int 0x80
    
    ; Safe return to the main loop
.safe_loop:
    jmp .calc_loop

read_and_parse_number:
    mov eax, 4
    mov ebx, 1
    cmp byte [first_num_set], 0
    jne .is_second
    mov ecx, msg1
    mov edx, len1
    jmp .do_read
.is_second:
    mov ecx, msg3
    mov edx, len3
.do_read:
    int 0x80
    mov eax, 3
    mov ebx, 0
    mov ecx, num_buf
    mov edx, 32
    int 0x80
    mov esi, num_buf
    call parse_fixed_point
    ret

parse_fixed_point:
    xor eax, eax        ; Low 32 bits
    xor edx, edx        ; High 32 bits (for 64-bit numbers)
    xor ebx, ebx        ; Fractional part
    mov edi, 100        ; Multiplier for fractional part
    mov byte [is_negative], 0

    cmp byte [esi], '-'
    jne .parse_integer_part
    mov byte [is_negative], 1
    inc esi

.parse_integer_part:
    movzx ecx, byte [esi]
    cmp cl, '.'
    je .parse_fractional_part
    cmp cl, '0'
    jl .done_parsing
    cmp cl, '9'
    jg .done_parsing
    
    ; Check if we'll overflow when multiplying by 10
    cmp edx, 429496729    ; 2^32 / 10 (approximately)
    ja .overflow_error
    cmp edx, 429496729
    jne .safe_to_mul
    cmp eax, 0xFFFFFFFF - 9    ; Check if we can add the digit
    ja .overflow_error
    
.safe_to_mul:
    ; Multiply current value by 10
    push ecx
    mov ecx, 10
    push edx
    mul ecx                ; EDX:EAX = EAX * 10
    pop ecx                ; Original EDX value
    push eax               ; Save low result
    mov eax, ecx          ; High dword
    mul dword [ten]       ; Multiply high dword by 10
    pop ecx                ; Low result into ECX
    add edx, eax          ; Add high result to EDX
    mov eax, ecx          ; Restore low result to EAX
    pop ecx                ; Restore original digit
    
    ; Add digit to result
    sub cl, '0'
    add eax, ecx
    adc edx, 0            ; Add carry to high dword
    jc .overflow_error    ; If carry is set, we overflowed
    
    inc esi
    jmp .parse_integer_part

.parse_fractional_part:
    inc esi

.fractional_loop:
    movzx ecx, byte [esi]
    cmp cl, '0'
    jl .done_parsing
    cmp cl, '9'
    jg .done_parsing
    sub cl, '0'
    
    ; Process fractional part
    push eax
    push edx
    mov eax, ecx
    mul edi               ; Multiply digit by position value
    add ebx, eax          ; Add to fractional part
    
    ; Divide position value by 10
    mov eax, edi
    xor edx, edx
    div dword [ten]
    mov edi, eax
    
    pop edx
    pop eax
    
    inc esi
    jmp .fractional_loop

.overflow_error:
    ; Return max value instead of jumping to avoid stack issues
    mov eax, 0x7FFFFFFF
    mov edx, 0x7FFFFFFF
    ret

.done_parsing:
    ; Apply scale factor (multiply by 1000)
    push ebx              ; Save fractional part
    
    mov ebx, 1000
    push edx              ; Save high dword
    mul ebx               ; EDX:EAX = EAX * 1000
    mov ecx, edx          ; Save high part of low*1000
    pop edx               ; Restore original high dword
    push eax              ; Save low part of result
    
    mov eax, edx
    mul ebx               ; EDX:EAX = original high * 1000
    add eax, ecx          ; Add high part of low*1000
    adc edx, 0            ; Add carry to highest part
    jc .overflow_error    ; Check for overflow
    
    ; Result is in EDX:EAX
    mov ecx, eax          ; Save new high part
    pop eax               ; Restore low part
    mov edx, ecx          ; Move high part to EDX
    
    pop ebx               ; Restore fractional part
    
    ; Add fractional part
    add eax, ebx          ; Add fraction to low dword
    adc edx, 0            ; Add carry to high dword
    
    ; Apply sign
    cmp byte [is_negative], 1
    jne .ret_parse
    
    ; Negate the 64-bit number (two's complement)
    not eax
    not edx
    add eax, 1
    adc edx, 0
    
.ret_parse:
    ret

print_fixed_point:
    mov eax, [result_val]
    mov edx, [result_val+4]
    
    ; Check if negative
    test edx, edx
    js .negative_number
    jmp .positive_number
    
.negative_number:
    ; Print minus sign
    push eax
    push edx
    mov eax, 4
    mov ebx, 1
    mov ecx, minus
    mov edx, 1
    int 0x80
    pop edx
    pop eax
    
    ; Negate the 64-bit number
    not eax
    not edx
    add eax, 1
    adc edx, 0
    
.positive_number:
    ; Divide by scale factor to get integer and fractional parts
    push edx           ; Save high part
    push eax           ; Save low part
    
    mov ebx, 1000      ; Scale factor
    
    ; Check if we need 64-bit division
    test edx, edx
    jnz .large_division
    
    ; 32-bit division is sufficient
    xor edx, edx
    div ebx            ; EAX = integer part, EDX = fractional part
    mov esi, edx       ; Save fractional part
    mov [result_val], eax  ; Save integer part for printing
    xor edx, edx       ; Clear high part
    
    call print_integer
    
    ; Check if we have a fractional part
    test esi, esi
    jz .skip_fraction
    
    ; Print decimal point
    push esi
    mov eax, 4
    mov ebx, 1
    mov ecx, dot
    mov edx, 1
    int 0x80
    pop esi
    
    ; Print fractional part
    mov eax, esi
    call print_fraction
    
.skip_fraction:
    ; Clean up stack
    add esp, 8         ; Remove the two saved values
    jmp .end_print
    
.large_division:
    ; Implement 64-bit / 32-bit division
    pop eax            ; Restore low part
    pop edx            ; Restore high part
    
    ; High dword / divisor
    mov ebx, 1000
    mov eax, edx
    xor edx, edx
    div ebx            ; EAX = quotient, EDX = remainder
    
    mov [result_val+4], eax  ; Store high part of integer
    mov [temp_high], edx     ; Store remainder for next division
    
    ; (remainder << 32 | low) / divisor
    mov eax, [result_val]    ; Get original low part
    mov edx, [temp_high]     ; Get remainder from previous division
    div ebx                  ; EAX = low quotient, EDX = final remainder
    
    mov [result_val], eax    ; Store low part of integer
    mov esi, edx             ; Save fractional part
    
    call print_large_integer
    
    ; Check if we have a fractional part
    test esi, esi
    jz .end_print
    
    ; Print decimal point
    push esi
    mov eax, 4
    mov ebx, 1
    mov ecx, dot
    mov edx, 1
    int 0x80
    pop esi
    
    ; Print fractional part
    mov eax, esi
    call print_fraction

.end_print:
    ret

print_integer:
    mov eax, [result_val]   ; Get integer part
    mov edi, integer_buf
    call itoa
    mov eax, 4
    mov ebx, 1
    mov edx, ecx
    mov ecx, integer_buf
    int 0x80
    ret

print_large_integer:
    ; Handle the case where we have a 64-bit integer part
    mov edx, [result_val+4]  ; Check high part
    test edx, edx
    jz .print_low_only       ; If high part is zero, just print low part
    
    ; Convert high part to string first
    mov eax, [result_val+4]
    mov edi, integer_buf
    call itoa
    
    ; Now we need to add the low part with padding
    mov eax, [result_val]    ; Get low part
    mov edi, integer_buf
    add edi, ecx             ; Move to end of buffer
    
    ; Format low part with leading zeros
    push eax
    mov ecx, 9               ; We need 9 digits for low part
    mov ebx, 1000000000      ; For checking which digits to print
    
.format_loop:
    pop eax
    push eax
    push ecx
    push ebx
    
    xor edx, edx
    div ebx                  ; Divide by the current power of 10
    add al, '0'              ; Convert to ASCII
    mov [edi], al            ; Store digit
    inc edi
    
    pop ebx
    pop ecx
    
    ; Update number for next iteration
    pop eax
    push eax
    xor edx, edx
    div ebx
    mov eax, edx             ; Keep remainder for next digit
    
    ; Update divisor for next position
    push eax
    mov eax, ebx
    xor edx, edx
    mov ebx, 10
    div ebx                  ; Divide by 10 for next power
    mov ebx, eax
    pop eax
    
    loop .format_loop
    pop eax
    
    ; Calculate total length
    mov edx, edi
    sub edx, integer_buf     ; Length of the string
    mov ecx, integer_buf     ; Pointer to the string
    
    ; Print the result
    mov eax, 4
    mov ebx, 1
    int 0x80
    ret
    
.print_low_only:
    mov eax, [result_val]    ; Just print low part
    mov edi, integer_buf
    call itoa
    
    mov eax, 4
    mov ebx, 1
    mov edx, ecx             ; Length from itoa
    mov ecx, integer_buf
    int 0x80
    ret

print_fraction:
    mov edi, fraction_buf
    call itoa_fixed
    mov eax, 4
    mov ebx, 1
    mov ecx, fraction_buf
    mov edx, 3               ; Always print 3 digits
    int 0x80
    ret

itoa:
    ; Convert integer to ASCII string
    mov ebx, 10
    xor ecx, ecx
    
    ; Handle zero case
    test eax, eax
    jnz .itoa_push_loop
    mov byte [edi], '0'
    inc edi
    mov ecx, 1
    ret
    
.itoa_push_loop:
    inc ecx
    xor edx, edx
    div ebx
    add dl, '0'
    push edx
    test eax, eax
    jnz .itoa_push_loop
    
    mov edx, ecx         ; Save length
    
.itoa_pop_loop:
    pop eax
    mov [edi], al
    inc edi
    loop .itoa_pop_loop
    
    mov ecx, edx         ; Restore length
    ret

itoa_fixed:
    ; Convert fractional part to ASCII
    ; EAX contains the fraction (0-999)
    
    ; Ensure we have 3 digits
    mov ecx, 1000
    xor edx, edx
    div ecx              ; Should always be < 1000, just in case
    mov eax, edx         ; Get remainder (0-999)
    
    ; Format as 3 digits
    mov edi, fraction_buf
    
    ; Hundreds digit
    mov ebx, 100
    xor edx, edx
    div ebx
    add al, '0'
    mov [edi], al
    mov eax, edx
    
    ; Tens digit
    mov ebx, 10
    xor edx, edx
    div ebx
    add al, '0'
    mov [edi+1], al
    
    ; Ones digit
    add dl, '0'
    mov [edi+2], dl
    
    ret