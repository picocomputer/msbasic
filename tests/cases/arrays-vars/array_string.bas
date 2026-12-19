DIM S$(3)
FOR I=0 TO 3:S$(I)=CHR$(65+I):NEXT
FOR I=0 TO 3:PRINT S$(I);:NEXT:PRINT
S$(1)=S$(1)+S$(2):PRINT S$(1);LEN(S$(1))
DIM T$(1,1):T$(1,1)="Z":PRINT T$(1,1);"[";T$(0,0);"]"
